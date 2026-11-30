local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality

local child, T = utils.new_child_set()

local patch = utils.patch
local orig_stdpath, orig_ltex_data, ltex_test_dir, active_ltex_client

--- Load the LTeX configuration.
---@return table
local function load_ltex() return loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua"))() end

--- Load the Marksman configuration.
---@return table
local function load_marksman() return loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "marksman.lua"))() end

--- Start real marksman without a workspace folder and return the file-operation
--- globs it advertises. That mode is what used to produce `**/*.{}`.
---@param ch MiniTest.child
---@return string[]
local function marksman_globs(ch)
  return ch.lua([[
    local cfg = vim.deepcopy(vim.lsp.config["marksman"])
    cfg.root_dir = false

    local id = vim.lsp.start(cfg)
    vim.wait(10000, function()
      local c = vim.lsp.get_client_by_id(id)
      return c ~= nil and c.initialized
    end, 100)

    local client = assert(vim.lsp.get_client_by_id(id), "marksman did not start")
    local ops = vim.tbl_get(client.server_capabilities, "workspace", "fileOperations") or {}

    local globs = {}
    for _, spec in pairs(ops) do
      for _, filter in ipairs(spec.filters or {}) do
        table.insert(globs, filter.pattern.glob)
      end
    end

    client:stop()
    return globs
  ]])
end

--- Create a client stub for LSP tests.
---@param lsp_config table
---@return table
local function make_client(lsp_config)
  local client = {
    id = -1,
    config = lsp_config,
    handlers = {},
    notified = {},
  }

  function client.notify(_, method, params) table.insert(client.notified, { method = method, params = params }) end
  function client.request() end
  function client.exec_cmd(self, command, context) return self.commands[command.command](command, context) end
  return client
end

--- Attach the LSP configuration to a client stub.
---@param lsp_config table
---@return table
local function attach(lsp_config)
  local client = make_client(lsp_config)
  lsp_config.on_attach(client, 1)
  active_ltex_client = client
  return client
end

--- Run a registered LTeX command.
---@param cmd string
---@param arguments? table
local function run_ltex(cmd, arguments)
  local handler = active_ltex_client.commands[cmd]
  assert(handler, "LTeX command is not registered")
  local is_attached = vim.lsp.buf_is_attached
  patch(vim.lsp, "buf_is_attached", function(bufnr, id) return id == -1 or is_attached(bufnr, id) end)
  local ok, err = pcall(handler, { title = cmd, command = cmd, arguments = { arguments or {} } }, { method = "workspace/executeCommand", client_id = -1, bufnr = 1 })
  patch(vim.lsp, "buf_is_attached", is_attached)
  assert(ok, err)
end

--- Load the notes LSP module.
---@return notes.lsp
local function load_notes_lsp() return require("notes.lsp") end

T["lsp setup"] = new_set()

T["lsp setup"]["ltex_plus never auto-enables"] = function()
  local temp_dir = utils.create_temp_dir(child)

  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua(string.format([[require("notes.config").setup({ path = %q })]], temp_dir))

  local enabled = child.lua_get("_G.captured_lsp_enable")

  eq(#enabled, 1)
  eq(enabled[1], "marksman")
end

T["lsp setup"]["can disable marksman (ltex_plus stays detached)"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { marksman = { enabled = false } } })]])

  local enabled = child.lua_get("_G.captured_lsp_enable")

  eq(#enabled, 0)
end

T["lsp setup"]["can disable ltex_plus"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { ltex_plus = { enabled = false } } })]])

  local enabled = child.lua_get("_G.captured_lsp_enable")

  eq(#enabled, 1)
  eq(enabled[1], "marksman")
end

T["lsp setup"]["can disable both"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { marksman = { enabled = false }, ltex_plus = { enabled = false } } })]])

  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp setup"]["lsp = false disables all servers"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = false })]])

  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp setup"]["can configure ltex_plus languages via setup"] = function()
  local temp_dir = utils.create_temp_dir(child)

  child.lua([[
    _G.captured_lsp_config = nil
    _G.captured_lsp_enable = {}
    vim.lsp.config = function(name, opts) _G.captured_lsp_config = { name = name, opts = opts } end
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua(
    string.format(
      [[require("notes.config").setup({ path = %q, lsp = { marksman = { enabled = false }, ltex_plus = { enabled = true, languages = { default = "en-US", additionals = { "pt-BR", "fr-FR" } } } } })]],
      temp_dir
    )
  )

  local captured = child.lua_get("_G.captured_lsp_config")
  local notes_langs = captured.opts.settings.ltex.notes_languages
  local cfg_langs = child.lua_get("require('notes.config').ltex_languages")

  eq(captured.name, "ltex_plus")
  eq(captured.opts.settings.ltex.language, "en-US")
  eq(captured.opts.settings.ltex.languages, nil)
  eq(vim.tbl_contains(notes_langs, "en-US"), true)
  eq(vim.tbl_contains(notes_langs, "pt-BR"), true)
  eq(vim.tbl_contains(notes_langs, "fr-FR"), true)
  eq(#notes_langs, 3)
  eq(vim.tbl_contains(cfg_langs, "en-US"), true)
  eq(#cfg_langs, 3)
  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp config"] = new_set()

T["lsp config"]["marksman.lua is valid"] = function()
  local lsp_file = vim.fs.joinpath(vim.uv.cwd(), "lsp", "marksman.lua")

  eq(vim.uv.fs_stat(lsp_file) ~= nil, true)

  local config = loadfile(lsp_file)()

  eq(type(config), "table")
  eq(config.cmd[1], "marksman")
  eq(config.cmd[2], "server")
  eq(config.filetypes[1], "markdown")
  eq(config.single_file_support, true)
  eq(config.root_dir, nil)
  eq(type(config.root_markers), "table")
  eq(config.on_attach, nil)
end

T["lsp config"]["marksman uses root_markers"] = function()
  local lsp_file = vim.fs.joinpath(vim.uv.cwd(), "lsp", "marksman.lua")
  local config = loadfile(lsp_file)()

  eq(type(config.root_markers), "table")
  eq(vim.tbl_contains(config.root_markers, ".marksman.toml"), true)
  eq(vim.tbl_contains(config.root_markers, ".git"), true)
  eq(config.root_dir, nil)
end

T["lsp config"]["marksman on_init repairs the empty file-operation glob"] = function()
  local config = load_marksman()

  local client = {
    server_capabilities = {
      workspace = {
        fileOperations = {
          didCreate = { filters = { { pattern = { glob = "**/*.{}" } } } },
          didDelete = { filters = { { pattern = { glob = "**/*.{}" } } } },
        },
      },
    },
  }

  config.on_init(client)

  eq(client.server_capabilities.workspace.fileOperations.didCreate.filters[1].pattern.glob, "**/*.{md,markdown}")
  eq(client.server_capabilities.workspace.fileOperations.didDelete.filters[1].pattern.glob, "**/*.{md,markdown}")
end

T["lsp config"]["marksman on_init keeps a valid glob"] = function()
  local config = load_marksman()

  local client = { server_capabilities = { workspace = { fileOperations = { didDelete = { filters = { { pattern = { glob = "**/*.{md}" } } } } } } } }
  config.on_init(client)

  eq(client.server_capabilities.workspace.fileOperations.didDelete.filters[1].pattern.glob, "**/*.{md}")
end

T["lsp config"]["marksman on_init tolerates missing capabilities"] = function()
  local config = load_marksman()

  eq(pcall(config.on_init, { server_capabilities = {} }), true)
end

-- Regression test for the `**/*.{}` workaround in `lsp/marksman.lua`.
T["lsp config"]["marksman globs are valid with a real server"] = function()
  if not child.lua_get([[vim.fn.executable("marksman") == 1]]) then MiniTest.skip("marksman not installed") end

  local globs = marksman_globs(child)
  local invalid = vim.iter(globs):filter(function(glob) return not pcall(vim.glob.to_lpeg, glob) end):totable()

  eq(#globs > 0, true)
  eq(invalid, {})
end

T["lsp config"]["document checks preserve arguments and add the buffer URI"] = function()
  local result = child.lua([[
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    local request
    local client = { config = config, notify = function() end, request = function(_, method, params) request = { method = method, params = params } end }
    local buf = vim.api.nvim_get_current_buf()
    config.on_attach(client, buf)
    local argument = { custom = "kept" }
    client.commands["_ltex.checkDocument"]({ arguments = { argument } }, { bufnr = buf })
    return { method = request.method, argument = request.params.arguments[1], original = argument, uri = vim.uri_from_bufnr(buf) }
  ]])

  eq(result.method, "workspace/executeCommand")
  eq(result.argument, { custom = "kept", uri = result.uri })
  eq(result.original, result.argument)
end

T["lsp config"]["document checks use the requesting client and buffer"] = function()
  local result = child.lua([[
    local first = vim.api.nvim_create_buf(true, false)
    local second = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(first, vim.fn.tempname() .. "-first.md")
    vim.api.nvim_buf_set_name(second, vim.fn.tempname() .. "-second.md")
    local requests = {}
    local function start(buf, label)
      local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
      config.name = "ltex_plus"
      config.cmd = function(dispatchers)
        local closing = false
        return {
          request = function(method, params, callback)
            if method == "initialize" then
              callback(nil, { capabilities = { textDocumentSync = 1, executeCommandProvider = { commands = { "_ltex.checkDocument" } } } })
            else
              if method == "workspace/executeCommand" then table.insert(requests, { client = label, uri = params.arguments[1].uri }) end
              callback(nil, nil)
            end
            return true
          end,
          notify = function(method)
            if method == "exit" then
              closing = true
              dispatchers.on_exit(0, 15)
            end
            return true
          end,
          is_closing = function() return closing end,
          terminate = function() closing = true end,
        }
      end
      return assert(vim.lsp.start(config, { bufnr = buf, reuse_client = function() return false end }))
    end
    local first_id, second_id = start(first, "first"), start(second, "second")
    assert(vim.wait(3000, function()
      local a, b = vim.lsp.get_client_by_id(first_id), vim.lsp.get_client_by_id(second_id)
      return a and a.initialized and b and b.initialized and vim.lsp.buf_is_attached(first, first_id) and vim.lsp.buf_is_attached(second, second_id)
    end))
    local first_client = assert(vim.lsp.get_client_by_id(first_id))
    first_client:exec_cmd({ title = "Check", command = "_ltex.checkDocument", arguments = {} }, { bufnr = first })
    assert(vim.wait(3000, function() return #requests > 0 end))
    local attached = false
    vim.api.nvim_create_autocmd("LspAttach", { buffer = second, callback = function(args) if args.data.client_id == first_id then attached = true end end })
    assert(vim.lsp.buf_attach_client(second, first_id))
    assert(vim.wait(3000, function() return attached end))
    first_client:exec_cmd({ title = "Check", command = "_ltex.checkDocument", arguments = {} }, { bufnr = first })
    assert(vim.wait(3000, function() return #requests == 2 end))
    local answer = { requests = requests, expected = vim.uri_from_bufnr(first) }
    first_client:stop(true)
    vim.lsp.get_client_by_id(second_id):stop(true)
    return answer
  ]])

  eq(result.requests, { { client = "first", uri = result.expected }, { client = "first", uri = result.expected } })
end

T["lsp config"]["invalid LTeX settings report an error without registering commands"] = function()
  local result = child.lua([[
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    config.settings.ltex = false
    local messages = {}
    vim.notify = function(message) table.insert(messages, message) end
    local previous = vim.lsp.commands["_ltex.addToDictionary"]
    local client = { config = config, notify = function() end, request = function() end }
    local ok, err = pcall(config.on_attach, client, 0)
    return { ok = ok, error = err and tostring(err) or "", messages = messages, registered = client.commands and client.commands["_ltex.addToDictionary"] ~= nil or false, global_unchanged = vim.lsp.commands["_ltex.addToDictionary"] == previous }
  ]])

  eq(result.ok, true)
  eq(result.registered, false)
  eq(result.global_unchanged, true)
  eq(#result.messages, 1)
  eq(result.messages[1]:find("Invalid LTeX settings", 1, true) ~= nil, true)
end

T["lsp config"]["ltex_plus.lua is valid"] = function()
  local lsp_file = vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")

  eq(vim.uv.fs_stat(lsp_file) ~= nil, true)

  local config = load_ltex()

  eq(type(config), "table")
  eq(config.cmd[1], "ltex-ls-plus")
  eq(config.filetypes[1], "markdown")
  eq(config.filetypes[2], "tex")
  eq(config.single_file_support, true)
  eq(type(config.on_attach), "function")
  eq(type(config.settings), "table")
  eq(type(config.settings.ltex), "table")
  eq(config.settings.ltex.language, "en-US")
  eq(type(config.settings.ltex.languages), "table")
  eq(type(config.settings.ltex.dictionary), "table")
  eq(config.settings.ltex.spellCheck, true)
end

T["lsp config"]["ltex_plus uses single_file_support"] = function()
  local config = load_ltex()

  eq(config.single_file_support, true)
  eq(config.root_dir, nil)
  eq(config.root_markers, nil)
end

T["lsp config"]["health check runs without error"] = function()
  local ok = child.lua_get([[pcall(function() require("notes.health").check() end)]])

  eq(ok, true)
end

T["ltex commands"] = new_set({
  hooks = {
    pre_case = function()
      orig_stdpath = vim.fn.stdpath
      orig_ltex_data = package.loaded["notes.lsp.utils"]
      ltex_test_dir = vim.fn.tempname()
      vim.fn.mkdir(ltex_test_dir, "p")
      patch(vim.fn, "stdpath", function(name)
        if name == "data" then return ltex_test_dir end
        return orig_stdpath(name)
      end)
      package.loaded["notes.lsp.utils"] = nil
    end,
    post_case = function()
      patch(vim.fn, "stdpath", orig_stdpath)
      package.loaded["notes.lsp.utils"] = orig_ltex_data
      vim.fn.delete(ltex_test_dir, "rf")
    end,
  },
})

T["ltex commands"]["addToDictionary sends didChangeConfiguration"] = function()
  local lsp_config = load_ltex()
  local client = attach(lsp_config)

  local before = #client.notified
  run_ltex("_ltex.addToDictionary", { words = { ["en-US"] = { "testword" } } })

  local after_calls = vim.tbl_filter(function(n) return n.method == "workspace/didChangeConfiguration" end, client.notified)

  eq(#after_calls > before, true)
end

T["ltex commands"]["reload_settings does not send languages to ltex"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US", "pt-BR" }
  local client = attach(lsp_config)

  run_ltex("_ltex.addToDictionary", { words = { ["en-US"] = { "testword" } } })

  local notif = vim.tbl_filter(function(n) return n.method == "workspace/didChangeConfiguration" end, client.notified)

  eq(notif[1].params.settings.languages, nil)
end

vim
  .iter({
    { cmd = "_ltex.disableRules", arg = "ruleIds", val = "RULE_X", msg = "RULE_X" },
    { cmd = "_ltex.hideFalsePositives", arg = "falsePositives", val = "fp-string", msg = "en%-US" },
    { cmd = "_ltex.addToDictionary", arg = "words", val = "testword", msg = "testword" },
  })
  :each(function(c)
    T["ltex commands"][string.format("notifies on %s", c.cmd)] = function()
      local lsp_config = load_ltex()
      attach(lsp_config)

      local notified = {}
      local orig = vim.notify
      patch(vim, "notify", function(msg, _, _) table.insert(notified, msg) end)

      run_ltex(c.cmd, { [c.arg] = { ["en-US"] = { c.val } } })

      patch(vim, "notify", orig)
      eq(#notified, 1)
      eq(notified[1]:find(c.msg) ~= nil, true)
    end
  end)

T["ltex commands"]["disableRules sends didChangeConfiguration"] = function()
  local lsp_config = load_ltex()
  local client = attach(lsp_config)

  local before = #client.notified
  run_ltex("_ltex.disableRules", { ruleIds = { ["en-US"] = { "RULE_X" } } })

  local after_calls = vim.tbl_filter(function(n) return n.method == "workspace/didChangeConfiguration" end, client.notified)

  eq(#after_calls > before, true)
end

T["ltex commands"]["no textDocument/codeAction handler override after on_attach"] = function()
  local lsp_config = load_ltex()
  local client = attach(lsp_config)

  eq(client.handlers["textDocument/codeAction"], nil)
end

T["ltex commands"]["read_persisted_data populates settings on attach"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US" }

  local read_data = {
    dictionary = { ["en-US"] = { "foo", "bar" } },
    disabledRules = { ["en-US"] = { "RULE_X" } },
    hiddenFalsePositives = { ["en-US"] = { "fp" } },
  }

  local orig_fs_stat = vim.uv.fs_stat
  local orig_readfile = vim.fn.readfile
  patch(vim.uv, "fs_stat", function() return { type = "file" } end)
  patch(vim.fn, "readfile", function(path, _, _)
    local content = "{}"
    for category, data in pairs(read_data) do
      if path and path:find(category) then content = vim.fn.json_encode(data) end
    end

    return { content }
  end)

  attach(lsp_config)

  patch(vim.uv, "fs_stat", orig_fs_stat)
  patch(vim.fn, "readfile", orig_readfile)

  eq(lsp_config.settings.ltex.dictionary["en-US"][1], "foo")
  eq(lsp_config.settings.ltex.dictionary["en-US"][2], "bar")
  eq(lsp_config.settings.ltex.disabledRules["en-US"][1], "RULE_X")
  eq(lsp_config.settings.ltex.hiddenFalsePositives["en-US"][1], "fp")
end

T["ltex commands"]["pickLanguage notifies language set via select"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US", "pt-BR" }
  attach(lsp_config)

  local notified = {}
  local orig_notify = vim.notify
  local orig_select = vim.ui.select
  patch(vim, "notify", function(msg, _, _) table.insert(notified, msg) end)
  patch(vim.ui, "select", function(_, _, cb) cb("pt-BR") end)

  run_ltex("_ltex.pickLanguage")

  patch(vim, "notify", orig_notify)
  patch(vim.ui, "select", orig_select)
  eq(#notified, 1)
  eq(notified[1]:find("pt%-BR") ~= nil, true)
end

T["ltex commands"]["pickLanguage warns when no languages configured"] = function()
  local lsp_config = load_ltex()
  attach(lsp_config)

  local warned = false
  local select_called = false
  local orig_notify = vim.notify
  local orig_select = vim.ui.select
  patch(vim, "notify", function(_, level, _)
    if level == vim.log.levels.WARN then warned = true end
  end)
  patch(vim.ui, "select", function() select_called = true end)

  run_ltex("_ltex.pickLanguage")

  patch(vim, "notify", orig_notify)
  patch(vim.ui, "select", orig_select)
  eq(warned, true)
  eq(select_called, false)
end

T["ltex commands"]["pickLanguage uses vim.ui.select when languages is set"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US", "pt-BR" }
  attach(lsp_config)

  local input_called = false
  local select_called = false
  local orig_input = vim.ui.input
  local orig_select = vim.ui.select
  patch(vim.ui, "input", function() input_called = true end)
  patch(vim.ui, "select", function() select_called = true end)

  run_ltex("_ltex.pickLanguage")

  patch(vim.ui, "input", orig_input)
  patch(vim.ui, "select", orig_select)
  eq(select_called, true)
  eq(input_called, false)
end

T["ltex commands"]["pickLanguage strips the mark from the current language on select"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US", "pt-BR" }
  lsp_config.settings.ltex.language = "en-US"
  local client = attach(lsp_config)

  local orig_select = vim.ui.select
  patch(vim.ui, "select", function(_, _, cb) cb("pt-BR [*]") end)

  client.notified = {}
  run_ltex("_ltex.pickLanguage")

  patch(vim.ui, "select", orig_select)
  eq(lsp_config.settings.ltex.language, "pt-BR")
end

T["ltex commands"]["notes.ltex_pick_language triggers the registered command"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US" }
  local client = attach(lsp_config)

  local select_called = false
  local orig_select, orig_get_clients = vim.ui.select, vim.lsp.get_clients
  patch(vim.ui, "select", function() select_called = true end)
  patch(vim.lsp, "get_clients", function() return { client } end)

  require("notes").ltex_pick_language()

  patch(vim.ui, "select", orig_select)
  patch(vim.lsp, "get_clients", orig_get_clients)
  eq(select_called, true)
end

T["ltex commands"]["notes.ltex_pick_language warns when no client is attached"] = function()
  local orig_get_clients = vim.lsp.get_clients
  local previous = vim.lsp.commands["_ltex.pickLanguage"]
  patch(vim.lsp, "get_clients", function() return {} end)
  vim.lsp.commands["_ltex.pickLanguage"] = function() error("stale global command") end

  local warned = false
  local orig_notify = vim.notify
  patch(vim, "notify", function(_, level, _)
    if level == vim.log.levels.WARN then warned = true end
  end)

  require("notes").ltex_pick_language()

  patch(vim.lsp, "get_clients", orig_get_clients)
  vim.lsp.commands["_ltex.pickLanguage"] = previous
  patch(vim, "notify", orig_notify)
  eq(warned, true)
end

T["notes lsp code actions"] = new_set()

T["notes lsp code actions"]["language action targets its document and leaves spellcheck attached"] = function()
  local result = child.lua([[
    local first = vim.api.nvim_create_buf(true, false)
    local second = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(first, vim.fn.tempname() .. "-first.md")
    vim.api.nvim_buf_set_name(second, vim.fn.tempname() .. "-second.md")
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    config.name = "ltex_plus"
    config.settings.ltex.notes_languages = { "en-US", "pt-BR" }
    config.cmd = function(dispatchers)
      local closing = false
      return {
        request = function(method, _, callback)
          callback(nil, method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil)
          return true
        end,
        notify = function(method)
          if method == "exit" then
            closing = true
            dispatchers.on_exit(0, 15)
          end
          return true
        end,
        is_closing = function() return closing end,
        terminate = function() closing = true end,
      }
    end
    local id = assert(vim.lsp.start(config, { bufnr = first }))
    assert(vim.wait(3000, function()
      local client = vim.lsp.get_client_by_id(id)
      return client and client.initialized and vim.lsp.buf_is_attached(first, id)
    end))
    assert(vim.lsp.buf_attach_client(second, id))
    vim.api.nvim_set_current_buf(second)
    local selected = false
    vim.ui.select = function(_, _, callback) selected = true; callback("pt-BR") end
    local server, methods = require("notes.lsp"), vim.lsp.protocol.Methods
    local notes_id = assert(server.start(first))
    assert(vim.wait(3000, function()
      local notes_client = vim.lsp.get_client_by_id(notes_id)
      return notes_client and notes_client.initialized
    end))
    local notes_client = assert(vim.lsp.get_client_by_id(notes_id))
    local response = assert(notes_client:request_sync(methods.textDocument_codeAction, {
      textDocument = { uri = vim.uri_from_bufnr(first) },
      range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 0 } },
      context = { diagnostics = {} },
    }, 3000, first))
    assert(not response.err, response.err and response.err.message)
    notes_client:exec_cmd(response.result[2].command, { bufnr = first })
    assert(vim.wait(3000, function() return selected end))
    local client = assert(vim.lsp.get_client_by_id(id))
    local answer = { selected = selected, first = vim.lsp.buf_is_attached(first, id), second = vim.lsp.buf_is_attached(second, id), language = client.config.settings.ltex.language }
    notes_client:stop(true)
    client:stop(true)
    return answer
  ]])

  eq(result, { selected = true, first = true, second = true, language = "pt-BR" })
end

T["notes lsp code actions"]["rejects a language action after LTeX detaches"] = function()
  local result = child.lua([[
    local server = require("notes.lsp")
    local methods = vim.lsp.protocol.Methods
    local started, response = false, nil
    vim.lsp.get_clients = function() return {} end
    vim.lsp.start = function() started = true end
    server.handlers[methods.workspace_executeCommand](
      { command = "notes.pick_language", arguments = { { uri = vim.uri_from_bufnr(0) } } },
      function(err) response = err end
    )
    return { started = started, code = response and response.code, message = response and response.message }
  ]])

  eq(result, { started = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams, message = "ltex-ls-plus not attached to this buffer" })
end

T["notes lsp code actions"]["language picker warns after LTeX detaches"] = function()
  local result = child.lua([[
    local buf = vim.api.nvim_get_current_buf()
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    config.name = "ltex_plus"
    config.settings.ltex.notes_languages = { "en-US", "pt-BR" }
    config.cmd = function(dispatchers)
      local closing = false
      return {
        request = function(method, _, callback)
          callback(nil, method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil)
          return true
        end,
        notify = function(method)
          if method == "exit" then
            closing = true
            dispatchers.on_exit(0, 15)
          end
          return true
        end,
        is_closing = function() return closing end,
        terminate = function() closing = true end,
      }
    end
    local id = assert(vim.lsp.start(config, { bufnr = buf }))
    assert(vim.wait(3000, function()
      local client = vim.lsp.get_client_by_id(id)
      return client and client.initialized and vim.lsp.buf_is_attached(buf, id)
    end))
    local pending, selected, messages = nil, false, {}
    vim.ui.select = function(_, _, callback) selected = true; pending = callback end
    vim.notify = function(message) table.insert(messages, message) end
    require("notes").ltex_pick_language()
    assert(selected and pending, "the language picker did not open")
    vim.lsp.buf_detach_client(buf, id)
    pending("pt-BR")
    local client = assert(vim.lsp.get_client_by_id(id))
    local language = client.config.settings.ltex.language
    selected = false
    require("notes").ltex_pick_language()
    client:stop(true)
    return { selected = selected, messages = messages, language = language }
  ]])

  eq(result, { selected = false, messages = { "ltex-ls-plus not attached to this buffer", "ltex-ls-plus not attached to this buffer" }, language = "en-US" })
end

T["notes lsp spellcheck toggle"] = new_set()

T["notes lsp spellcheck toggle"]["detaches only the current buffer"] = function()
  local notes_lsp = load_notes_lsp()
  local detached = {}
  local get_clients, detach = vim.lsp.get_clients, vim.lsp.buf_detach_client
  local current_buf = vim.api.nvim_get_current_buf

  patch(vim.lsp, "get_clients", function() return { { id = 7 } } end)
  patch(vim.lsp, "buf_detach_client", function(bufnr, id) table.insert(detached, { bufnr, id }) end)

  patch(vim.api, "nvim_get_current_buf", function() return 42 end)
  local called = false
  notes_lsp.handlers[vim.lsp.protocol.Methods.workspace_executeCommand]({ command = "notes.toggle_spellcheck" }, function() called = true end)
  patch(vim.api, "nvim_get_current_buf", current_buf)

  patch(vim.lsp, "buf_detach_client", detach)
  patch(vim.lsp, "get_clients", get_clients)

  eq(called, true)
  eq(detached, { { 42, 7 } })
end

T["notes lsp spellcheck toggle"]["rejects malformed command arguments"] = function()
  local result = child.lua([[
    local server = require("notes.lsp")
    local checked, response = false, nil
    vim.lsp.get_clients = function()
      checked = true
      return {}
    end
    local ok = pcall(server.handlers[vim.lsp.protocol.Methods.workspace_executeCommand], { command = "notes.toggle_spellcheck", arguments = { 17 } }, function(err) response = err end)
    return { ok = ok, checked = checked, code = response and response.code }
  ]])

  eq(result, { ok = true, checked = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams })
end

T["notes lsp spellcheck toggle"]["rejects a false command argument"] = function()
  local result = child.lua([[
    local server = require("notes.lsp")
    local checked, response = false, nil
    vim.lsp.get_clients = function()
      checked = true
      return {}
    end
    server.handlers[vim.lsp.protocol.Methods.workspace_executeCommand]({ command = "notes.toggle_spellcheck", arguments = { false } }, function(err) response = err end)
    return { checked = checked, code = response and response.code }
  ]])

  eq(result, { checked = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams })
end

T["notes lsp spellcheck toggle"]["rejects a non-string document URI"] = function()
  local result = child.lua([[
    local server = require("notes.lsp")
    local checked, response = false, nil
    vim.lsp.get_clients = function()
      checked = true
      return {}
    end
    local ok = pcall(server.handlers[vim.lsp.protocol.Methods.workspace_executeCommand], { command = "notes.toggle_spellcheck", arguments = { { uri = 17 } } }, function(err) response = err end)
    return { ok = ok, checked = checked, code = response and response.code }
  ]])

  eq(result, { ok = true, checked = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams })
end

T["notes lsp spellcheck toggle"]["detaches the requested buffer and keeps the other buffer attached"] = function()
  local result = child.lua([[
    local a = vim.api.nvim_create_buf(true, false)
    local b = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(a, vim.fn.tempname() .. ".md")
    vim.api.nvim_buf_set_name(b, vim.fn.tempname() .. ".md")
    local client_id = vim.lsp.start({
      name = "ltex_plus",
      cmd = function(dispatchers)
        local closing = false
        return {
          request = function(method, _, callback)
            callback(nil, method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil)
            return true
          end,
          notify = function(method)
            if method == "exit" then
              closing = true
              dispatchers.on_exit(0, 15)
            end
            return true
          end,
          is_closing = function() return closing end,
          terminate = function() closing = true end,
        }
      end,
    }, { bufnr = a })
    assert(vim.wait(3000, function() return #vim.lsp.get_clients({ name = "ltex_plus", bufnr = a }) == 1 end))
    assert(vim.lsp.buf_attach_client(b, client_id))
    vim.api.nvim_set_current_buf(b)
    local server = require("notes.lsp")
    local methods = vim.lsp.protocol.Methods
    local actions
    server.handlers[methods.textDocument_codeAction]({ textDocument = { uri = vim.uri_from_bufnr(a) } }, function(_, value) actions = value end)
    server.handlers[methods.workspace_executeCommand](actions[1].command, function() end)
    return { a = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = a }), b = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = b }) }
  ]])

  eq(result, { a = 0, b = 1 })
end

T["notes lsp spellcheck toggle"]["starts spellcheck in the requested buffer"] = function()
  local result = child.lua([[
    local a = vim.api.nvim_create_buf(true, false)
    local b = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(a, vim.fn.tempname() .. ".md")
    vim.api.nvim_buf_set_name(b, vim.fn.tempname() .. ".md")
    local config = {
      name = "ltex_plus",
      cmd = function(dispatchers)
        local closing = false
        return {
          request = function(method, _, callback)
            callback(nil, method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil)
            return true
          end,
          notify = function(method)
            if method == "exit" then
              closing = true
              dispatchers.on_exit(0, 15)
            end
            return true
          end,
          is_closing = function() return closing end,
          terminate = function() closing = true end,
        }
      end,
    }
    rawset(vim.lsp.config, "ltex_plus", config)
    assert(vim.lsp.start(config, { bufnr = b }))
    assert(vim.wait(3000, function() return #vim.lsp.get_clients({ name = "ltex_plus", bufnr = b }) == 1 end))
    vim.api.nvim_set_current_buf(b)
    local server = require("notes.lsp")
    local methods = vim.lsp.protocol.Methods
    local actions
    server.handlers[methods.textDocument_codeAction]({ textDocument = { uri = vim.uri_from_bufnr(a) } }, function(_, value) actions = value end)
    server.handlers[methods.workspace_executeCommand](actions[1].command, function() end)
    assert(vim.wait(3000, function() return #vim.lsp.get_clients({ name = "ltex_plus", bufnr = a }) == 1 end))
    return { a = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = a }), b = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = b }) }
  ]])

  eq(result, { a = 1, b = 1 })
end

T["notes lsp spellcheck toggle"]["starts ltex for the current buffer"] = function()
  local notes_lsp = load_notes_lsp()
  local started = {}
  local get_clients, start = vim.lsp.get_clients, vim.lsp.start
  local config = vim.lsp.config.ltex_plus
  local current_buf = vim.api.nvim_get_current_buf

  patch(vim.lsp, "get_clients", function() return {} end)
  patch(vim.lsp.config, "ltex_plus", { cmd = { "ltex-ls-plus" } })
  patch(vim.lsp, "start", function(_, opts) table.insert(started, opts.bufnr) end)
  patch(vim.api, "nvim_get_current_buf", function() return 9 end)

  notes_lsp.handlers[vim.lsp.protocol.Methods.workspace_executeCommand]({ command = "notes.toggle_spellcheck" }, function() end)

  patch(vim.api, "nvim_get_current_buf", current_buf)
  patch(vim.lsp, "start", start)
  patch(vim.lsp.config, "ltex_plus", config)
  patch(vim.lsp, "get_clients", get_clients)

  eq(started, { 9 })
end

T["notes lsp code actions"]["returns Pick language when ltex is attached"] = function()
  local orig_get_clients = vim.lsp.get_clients
  patch(vim.lsp, "get_clients", function(_) return { { name = "ltex_plus" } } end)

  local notes_lsp = load_notes_lsp()
  ---@type lsp.CodeAction[]
  local captured = {}
  notes_lsp.handlers[vim.lsp.protocol.Methods.textDocument_codeAction]({}, function(_, result) captured = result end)

  patch(vim.lsp, "get_clients", orig_get_clients)

  eq(#captured, 2)
  local titles = vim.tbl_map(function(a) return a.title end, captured)

  eq(vim.tbl_contains(titles, "Pick language"), true)
  eq(vim.tbl_contains(titles, "Disable spellcheck (current: enabled)"), true)
end

T["notes lsp code actions"]["does not return Pick language when ltex is detached"] = function()
  local orig_get_clients = vim.lsp.get_clients
  patch(vim.lsp, "get_clients", function(_) return {} end)

  local notes_lsp = load_notes_lsp()
  ---@type lsp.CodeAction[]
  local captured = {}
  notes_lsp.handlers[vim.lsp.protocol.Methods.textDocument_codeAction]({}, function(_, result) captured = result end)

  patch(vim.lsp, "get_clients", orig_get_clients)

  eq(#captured, 1)
  eq(captured[1].title, "Enable spellcheck (current: disabled)")
end

T["lsp setup"]["reconfiguration replaces and removes filetype hooks"] = function()
  local dir = utils.create_temp_dir(child)
  local result = child.lua(string.format(
    [[
      local config = require("notes.config")
      local starts = 0
      require("notes.lsp").start = function() starts = starts + 1 end
      local opts = { path = %q, lsp = { marksman = { enabled = false } } }
      config.setup(opts)
      config.setup(opts)
      vim.api.nvim_exec_autocmds("FileType", { pattern = "markdown" })
      local after_enabled = starts
      config.setup({ path = %q, lsp = false })
      vim.api.nvim_exec_autocmds("FileType", { pattern = "markdown" })
      return { after_enabled, starts }
    ]],
    dir,
    dir
  ))

  eq(result, { 1, 1 })
end

T["LSP handler errors produce a single response"] = function()
  local result = child.lua([[
    local lsp = require("notes.lsp")
    local original = vim.lsp.start
    local rpc
    vim.lsp.start = function(config)
      rpc = config.cmd({ on_exit = function() end })
      return 1
    end
    lsp.handlers["test/failure"] = function() error("expected failure") end
    lsp.start(vim.api.nvim_get_current_buf())
    vim.lsp.start = original
    local calls, response = 0
    rpc.request("test/failure", {}, function(err)
      calls = calls + 1
      response = err
    end)
    return { calls = calls, code = response and response.code }
  ]])

  eq(result, { calls = 1, code = vim.lsp.protocol.ErrorCodes.InternalError })
end

vim.iter({ "read", "stat", "invalid" }):each(function(failure)
  T["LTeX " .. failure .. " failure blocks only the affected category until repair"] = function()
    local root = utils.create_temp_dir(child)
    local result = child.lua(string.format(
      [[
        local root, failure = %q, %q
        local original_stdpath = vim.fn.stdpath
        vim.fn.stdpath = function(name)
          if name == "data" then return root end
          return original_stdpath(name)
        end
        package.loaded["notes.lsp.utils"] = nil
        local dir = vim.fs.joinpath(root, "ltex")
        vim.fn.mkdir(dir, "p")
        local dictionary, rules = vim.fs.joinpath(dir, "dictionary.json"), vim.fs.joinpath(dir, "disabledRules.json")
        local valid = '{"en-US":["original"]}'
        vim.fn.writefile({ failure == "invalid" and "{invalid" or valid }, dictionary)
        vim.fn.writefile({ '{"en-US":["old"]}' }, rules)
        local original_read, original_stat = vim.fn.readfile, vim.uv.fs_stat
        local before = original_read(dictionary, "b")
        if failure == "read" then vim.fn.readfile = function(path, ...)
          if path == dictionary then error("injected read failure") end
          return original_read(path, ...)
        end end
        if failure == "stat" then vim.uv.fs_stat = function(path, ...)
          if path == dictionary then return nil, "injected stat failure", "EACCES" end
          return original_stat(path, ...)
        end end
        local messages, notifications = {}, 0
        vim.notify = function(message) table.insert(messages, message) end
        local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
        config.settings.ltex.notes_languages = { "en-US" }
        local client = { config = config, notify = function() notifications = notifications + 1 end, request = function() end }
        local ok, err = pcall(function()
          config.on_attach(client, vim.api.nvim_get_current_buf())
          client.commands["_ltex.addToDictionary"]({ arguments = { { words = { ["en-US"] = { "new" } } } } })
        end)
        local blocked = vim.deep_equal(before, original_read(dictionary, "b"))
        local success_before = vim.iter(messages):any(function(message) return message:find("added to dictionary", 1, true) ~= nil end)
        local notified_failure = #messages > 0
        vim.fn.readfile, vim.uv.fs_stat = original_read, original_stat
        if ok then
          client.commands["_ltex.disableRules"]({ arguments = { { ruleIds = { ["en-US"] = { "new-rule" } } } } })
          vim.fn.writefile({ valid }, dictionary)
          client.commands["_ltex.addToDictionary"]({ arguments = { { words = { ["en-US"] = { "new" } } } } })
        end
        local rules_data = vim.json.decode(original_read(rules)[1])
        local dictionary_data = vim.json.decode(original_read(dictionary)[1])
        return {
          ok = ok,
          error = err and tostring(err) or "",
          blocked = blocked,
          failure = notified_failure,
          success_before = success_before,
          rules = rules_data["en-US"],
          dictionary = dictionary_data["en-US"],
          notifications = notifications,
        }
      ]],
      root,
      failure
    ))
    if not result.ok then error(result.error) end
    eq(result.blocked, true)
    eq(result.failure, true)
    eq(result.success_before, false)
    eq(result.rules, { "old", "new-rule" })
    eq(result.dictionary, { "original", "new" })
    eq(result.notifications, 2)
  end
end)

vim.iter({ "write", "partial", "mode", "mode_no_message", "close", "close_no_message", "rename", "rename_no_message" }):each(function(failure)
  T["LTeX " .. failure .. " failure preserves persisted data"] = function()
    local root = utils.create_temp_dir(child)
    local result = child.lua(string.format(
      [[
        local root, failure = %q, %q
        local original_stdpath = vim.fn.stdpath
        vim.fn.stdpath = function(name)
          if name == "data" then return root end
          return original_stdpath(name)
        end
        package.loaded["notes.lsp.utils"] = nil
        local dir = vim.fs.joinpath(root, "ltex")
        vim.fn.mkdir(dir, "p")
        local path = vim.fs.joinpath(dir, "dictionary.json")
        vim.fn.writefile({ '{"en-US":["old"]}' }, path)
        local before = vim.fn.readfile(path, "b")
        local messages, notifications = {}, 0
        vim.notify = function(message) table.insert(messages, message) end
        local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
        config.settings.ltex.notes_languages = { "en-US" }
        local client = { config = config, notify = function() notifications = notifications + 1 end, request = function() end }
        config.on_attach(client, vim.api.nvim_get_current_buf())
        local original_write, original_close, original_rename, original_mode = vim.uv.fs_write, vim.uv.fs_close, vim.uv.fs_rename, vim.uv.fs_fchmod
        if failure == "write" then vim.uv.fs_write = function() return nil, "injected write failure", "EIO" end end
        if failure == "partial" then vim.uv.fs_write = function(fd, data, offset) return original_write(fd, data:sub(1, 2), offset) end end
        if failure == "mode" then vim.uv.fs_fchmod = function() return nil, "injected mode failure", "EPERM" end end
        if failure == "mode_no_message" then vim.uv.fs_fchmod = function() return nil end end
        if failure == "close" then vim.uv.fs_close = function(fd)
          original_close(fd)
          return nil, "injected close failure", "EIO"
        end end
        if failure == "close_no_message" then vim.uv.fs_close = function(fd)
          original_close(fd)
          return nil
        end end
        if failure == "rename" then vim.uv.fs_rename = function() return nil, "injected rename failure", "EIO" end end
        if failure == "rename_no_message" then vim.uv.fs_rename = function() return nil end end
        local ok, err = pcall(client.commands["_ltex.addToDictionary"], { arguments = { { words = { ["en-US"] = { "new" } } } } })
        vim.uv.fs_write, vim.uv.fs_close, vim.uv.fs_rename, vim.uv.fs_fchmod = original_write, original_close, original_rename, original_mode
        local leftovers = vim.iter(vim.fs.dir(dir)):filter(function(name) return name ~= "dictionary.json" end):totable()
        return {
          ok = ok,
          error = err and tostring(err) or "",
          same = vim.deep_equal(before, vim.fn.readfile(path, "b")),
          messages = messages,
          notifications = notifications,
          settings = config.settings.ltex.dictionary["en-US"],
          leftovers = leftovers,
        }
      ]],
      root,
      failure
    ))
    if not result.ok then error(result.error) end
    eq(result.same, true)
    eq(result.notifications, 0)
    eq(result.settings, { "old" })
    eq(result.leftovers, {})
    eq(#result.messages, 1)
    local expected = failure == "partial" and "incomplete write"
      or failure == "mode_no_message" and "could not set temporary file permissions"
      or failure == "close_no_message" and "could not close temporary file"
      or failure == "rename_no_message" and "could not replace"
      or ("injected " .. failure .. " failure")
    eq(result.messages[1]:find(expected, 1, true) ~= nil, true)
  end
end)

T["LTeX persistence reports symlink resolution errors without writing"] = function()
  local root = utils.create_temp_dir(child)
  local result = child.lua(string.format(
    [[
      local root = %q
      local stdpath = vim.fn.stdpath
      vim.fn.stdpath = function(name)
        if name == "data" then return root end
        return stdpath(name)
      end
      package.loaded["notes.lsp.utils"] = nil
      local dir = vim.fs.joinpath(root, "ltex")
      vim.fn.mkdir(dir, "p")
      local target, link = vim.fs.joinpath(root, "dictionary.json"), vim.fs.joinpath(dir, "dictionary.json")
      vim.fn.writefile({ '{"en-US":["old"]}' }, target)
      assert(vim.uv.fs_symlink(target, link))
      local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
      config.settings.ltex.notes_languages = { "en-US" }
      local notifications, messages = 0, {}
      local client = { config = config, notify = function() notifications = notifications + 1 end, request = function() end }
      config.on_attach(client, vim.api.nvim_get_current_buf())
      local realpath = vim.uv.fs_realpath
      vim.uv.fs_realpath = function(path, ...)
        if path == link then return nil, "symlink resolution failed", "EACCES" end
        return realpath(path, ...)
      end
      vim.notify = function(message) table.insert(messages, message) end
      client.commands["_ltex.addToDictionary"]({ arguments = { { words = { ["en-US"] = { "new" } } } } })
      vim.uv.fs_realpath = realpath
      return { contents = vim.fn.readfile(target), kind = vim.uv.fs_lstat(link).type, notifications = notifications, messages = messages }
    ]],
    root
  ))

  eq(result.contents, { '{"en-US":["old"]}' })
  eq(result.kind, "link")
  eq(result.notifications, 0)
  eq(#result.messages, 1)
  eq(result.messages[1]:find("symlink resolution failed", 1, true) ~= nil, true)
end

T["LTeX persistence preserves symlinks and file permissions"] = function()
  local root = utils.create_temp_dir(child)
  local result = child.lua(string.format(
    [[
      local root = %q
      local original_stdpath = vim.fn.stdpath
      vim.fn.stdpath = function(name)
        if name == "data" then return root end
        return original_stdpath(name)
      end
      package.loaded["notes.lsp.utils"] = nil
      local dir = vim.fs.joinpath(root, "ltex")
      vim.fn.mkdir(dir, "p")
      local target, link = vim.fs.joinpath(root, "dictionary.json"), vim.fs.joinpath(dir, "dictionary.json")
      vim.fn.writefile({ '{"en-US":["old"]}' }, target)
      assert(vim.uv.fs_chmod(target, 416))
      assert(vim.uv.fs_symlink(target, link))
      local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
      config.settings.ltex.notes_languages = { "en-US" }
      local client = { config = config, notify = function() end, request = function() end }
      config.on_attach(client, vim.api.nvim_get_current_buf())
      client.commands["_ltex.addToDictionary"]({ arguments = { { words = { ["en-US"] = { "new" } } } } })
      return { kind = vim.uv.fs_lstat(link).type, mode = vim.uv.fs_stat(target).mode %% 512, words = vim.json.decode(vim.fn.readfile(target)[1])["en-US"] }
    ]],
    root
  ))
  eq(result, { kind = "link", mode = 416, words = { "old", "new" } })
end

return T
