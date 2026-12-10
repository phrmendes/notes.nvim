local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality

local child, T = utils.new_child_set()

local patch = utils.patch
local orig_stdpath = vim.fn.stdpath
local orig_ltex_data = nil ---@type NotesLspUtils|nil
local ltex_test_dir = ""
local active_ltex_client = nil ---@type NotesTestLtexClient|nil

--- Check whether a notification changes LTeX configuration.
---@param notification {method: string, params: {settings: NotesJsonObject}}
---@return boolean
local function is_configuration(notification) return notification.method == "workspace/didChangeConfiguration" end

--- Load the LTeX configuration.
---@return NotesTestLtexConfig
local function load_ltex()
  local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))() ---@type NotesTestLtexConfig
  assert(type(config) == "table")
  return config
end

--- Load the Marksman configuration.
---@return NotesTestMarksmanConfig
local function load_marksman()
  local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "marksman.lua")))() ---@type NotesTestMarksmanConfig
  assert(type(config) == "table")
  return config
end

--- Start real marksman without a workspace folder and return the file-operation
--- globs it advertises. That mode is what used to produce `**/*.{}`.
---@param ch MiniTest.child
---@return string[]
local function marksman_globs(ch)
  return ch.lua([[
    local cfg = vim.deepcopy(vim.lsp.config["marksman"])
    cfg.root_dir = nil

    local id = vim.lsp.start(cfg)
    vim.wait(10000, function()
      local c = vim.lsp.get_client_by_id(id)
      return c ~= nil and c.initialized
    end, 100)

    local client = assert(vim.lsp.get_client_by_id(id), "marksman did not start")
    local ops = vim.tbl_get(client.server_capabilities, "workspace", "fileOperations") or {}

    local globs = {}
    vim.iter(pairs(ops)):each(function(_, spec)
      vim.iter(spec.filters or {}):each(function(filter) table.insert(globs, filter.pattern.glob) end)
    end)

    client:stop()
    return globs
  ]])
end

--- Create a client stub for LSP tests.
---@param lsp_config NotesTestLtexConfig
---@return NotesTestLtexClient
local function make_client(lsp_config)
  ---@type NotesTestLtexClient
  local client = {
    id = -1,
    config = lsp_config,
    handlers = {},
    commands = {},
    notified = {},
    notify = function(self, method, params) table.insert(self.notified, { method = method, params = params }) end,
    request = function() end,
    exec_cmd = function(self, command, context) return self.commands[command.command](command, context) end,
  }
  return client
end

--- Attach the LSP configuration to a client stub.
---@param lsp_config NotesTestLtexConfig
---@return NotesTestLtexClient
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
  local client = assert(active_ltex_client, "LTeX client is not attached")
  local handler = client.commands[cmd]
  assert(handler, "LTeX command is not registered")
  local is_attached = vim.lsp.buf_is_attached
  patch(vim.lsp, "buf_is_attached", function(bufnr, id) return id == -1 or is_attached(bufnr, id) end)
  local ok, err = pcall(handler, { title = cmd, command = cmd, arguments = { arguments or {} } }, { method = "workspace/executeCommand", client_id = -1, bufnr = 1 })
  patch(vim.lsp, "buf_is_attached", is_attached)
  assert(ok, err)
end

T["lsp setup"] = new_set()

T["lsp setup"]["ltex_plus never auto-enables"] = function()
  local temp_dir = utils.temp_dir()

  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua(string.format([[require("notes.config").setup({ path = %q })]], temp_dir))

  local enabled = child.lua_get("_G.captured_lsp_enable") ---@type string[]
  assert(vim.islist(enabled))

  eq(#enabled, 1)
  eq(enabled[1], "marksman")
end

T["lsp setup"]["can disable marksman (ltex_plus stays detached)"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { marksman = { enabled = false } } })]])

  local enabled = child.lua_get("_G.captured_lsp_enable") ---@type string[]
  assert(vim.islist(enabled))

  eq(#enabled, 0)
end

T["lsp setup"]["can disable ltex_plus"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { ltex_plus = { enabled = false } } })]])

  local enabled = child.lua_get("_G.captured_lsp_enable") ---@type string[]
  assert(vim.islist(enabled))

  eq(#enabled, 1)
  eq(enabled[1], "marksman")
end

T["lsp setup"]["can disable both"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = { marksman = { enabled = false }, ltex_plus = { enabled = false } } })]])

  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp setup"]["lsp = false disables all servers"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  child.lua([[
    _G.captured_lsp_enable = {}
    vim.lsp.enable = function(name) table.insert(_G.captured_lsp_enable, name) end
  ]])

  child.lua([[require("notes.config").setup({ path = require("notes.config").path, lsp = false })]])

  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp setup"]["can configure ltex_plus languages via setup"] = function()
  local temp_dir = utils.temp_dir()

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

  local captured = child.lua_get("_G.captured_lsp_config") ---@type {name: string, opts: {settings: {ltex: {notes_languages: string[], language: string, languages: string[]|nil}}}}
  assert(type(captured) == "table")
  local notes_langs = captured.opts.settings.ltex.notes_languages
  local cfg_langs = child.lua_get("require('notes.config').ltex_languages") ---@type string[]
  assert(vim.islist(cfg_langs))

  eq(captured.name, "ltex_plus")
  eq(captured.opts.settings.ltex.language, "en-US")
  eq(captured.opts.settings.ltex.languages, nil)
  eq(vim.list_contains(notes_langs, "en-US"), true)
  eq(vim.list_contains(notes_langs, "pt-BR"), true)
  eq(vim.list_contains(notes_langs, "fr-FR"), true)
  eq(#notes_langs, 3)
  eq(vim.list_contains(cfg_langs, "en-US"), true)
  eq(#cfg_langs, 3)
  eq(#child.lua_get("_G.captured_lsp_enable"), 0)
end

T["lsp setup"]["preserves ordered additional languages and their duplicates"] = function()
  local dir = utils.temp_dir()
  ---@type string[]
  local languages = child.lua(
    [[
    local dir = ...
    local err = require("notes.config").setup({
      path = dir,
      lsp = { marksman = false, ltex_plus = { languages = { default = "en-US", additionals = { "pt-BR", "en-US", "fr-FR", "pt-BR" } } } },
    })
    assert(not err, err)
    return require("notes.config").ltex_languages
  ]],
    { dir }
  )

  eq(languages, { "en-US", "pt-BR", "fr-FR", "pt-BR" })
end

local lsp_config_cases = new_set() ---@type table<string, fun()>
T["lsp config"] = lsp_config_cases

T["lsp config"]["marksman.lua is valid"] = function()
  local lsp_file = vim.fs.joinpath(vim.uv.cwd(), "lsp", "marksman.lua")

  eq(vim.uv.fs_stat(lsp_file) ~= nil, true)

  local config = load_marksman()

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
  local config = load_marksman()

  eq(type(config.root_markers), "table")
  eq(vim.list_contains(config.root_markers, ".marksman.toml"), true)
  eq(vim.list_contains(config.root_markers, ".git"), true)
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
  ---@type {method: string, argument: {custom: string, uri: string}, original: {custom: string, uri: string}, uri: string}
  local result = child.lua([[
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    local request
    local client = { config = config, notify = function() end, request = function(_, method, params) request = { method = method, params = params } end }
    local buf = vim.api.nvim_get_current_buf()
    config.on_attach(client, buf)
    local argument = { custom = "kept" }
    client.commands["_ltex.checkDocument"]({ arguments = { argument } }, { bufnr = buf })
    return { method = request.method, argument = request.params.arguments[1], original = argument, uri = vim.uri.from_buf(buf) }
  ]])

  assert(type(result) == "table")
  eq(result.method, "workspace/executeCommand")
  eq(result.argument, { custom = "kept", uri = result.uri })
  eq(result.original, result.argument)
end

T["lsp config"]["document checks use the requesting client and buffer"] = function()
  ---@type {requests: {client: string, uri: string}[], expected: string}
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
    local answer = { requests = requests, expected = vim.uri.from_buf(first) }
    first_client:stop(true)
    vim.lsp.get_client_by_id(second_id):stop(true)
    return answer
  ]])

  assert(type(result) == "table")
  eq(result.requests, { { client = "first", uri = result.expected }, { client = "first", uri = result.expected } })
end

vim.iter({ "missing arguments", "non-table payload", "missing words", "empty language", "invalid language values", "invalid item" }):each(function(kind)
  lsp_config_cases["rejects malformed LTeX dictionary commands: " .. kind] = function()
    local root = utils.temp_dir()
    ---@type {ok: boolean, error: string, messages: string[], notifications: integer, unchanged: boolean, contents: string[]}
    local result = child.lua(
      [[
        local root, kind = ...
        local stdpath = vim.fn.stdpath
        vim.fn.stdpath = function(name) if name == "data" then return root end; return stdpath(name) end
        package.loaded["notes.lsp.utils"] = nil
        local dir = vim.fs.joinpath(root, "ltex")
        local file = vim.fs.joinpath(dir, "dictionary.json")
        vim.fn.mkdir(dir, "p")
        vim.fn.writefile({ '{"en-US":["kept"]}' }, file)
        local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
        config.settings.ltex.notes_languages = { "en-US" }
        local notifications, messages = 0, {}
        local client = { config = config, notify = function() notifications = notifications + 1 end, request = function() end }
        config.on_attach(client, vim.api.nvim_get_current_buf())
        local before = vim.deepcopy(config.settings.ltex.dictionary)
        vim.notify = function(message) table.insert(messages, message) end
        local arguments = {
          ["non-table payload"] = { 17 },
          ["missing words"] = { {} },
          ["empty language"] = { { words = { [""] = { "valid" } } } },
          ["invalid language values"] = { { words = { ["en-US"] = "not a list" } } },
          ["invalid item"] = { { words = { ["en-US"] = { "valid", 17 } } } },
        }
        local command = { title = "Add", command = "_ltex.addToDictionary", arguments = arguments[kind] }
        local ok, err = pcall(client.commands["_ltex.addToDictionary"], command, { bufnr = vim.api.nvim_get_current_buf() })
        return { ok = ok, error = err and tostring(err) or "", messages = messages, notifications = notifications, unchanged = vim.deep_equal(before, config.settings.ltex.dictionary), contents = vim.fn.readfile(file) }
      ]],
      { root, kind }
    )
    assert(type(result) == "table")
    eq(result.ok, true)
    eq(#result.messages, 1)
    eq(result.notifications, 0)
    eq(result.unchanged, true)
    eq(result.contents, { '{"en-US":["kept"]}' })
  end
end)

T["lsp config"]["invalid LTeX settings report an error without registering commands"] = function()
  ---@type {ok: boolean, error: string, messages: string[], registered: boolean, global_unchanged: boolean}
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

  assert(type(result) == "table")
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

T["lsp config"]["health check runs without error"] = function()
  local ok = child.lua_get([[pcall(function() require("notes.health").check() end)]]) ---@type boolean

  eq(ok, true)
end

T["ltex commands"] = new_set({
  hooks = {
    pre_case = function()
      orig_stdpath = vim.fn.stdpath
      local loaded = package.loaded["notes.lsp.utils"] ---@type NotesLspUtils|nil
      if loaded ~= nil then assert(type(loaded) == "table") end
      orig_ltex_data = loaded
      ltex_test_dir = vim.fn.tempname()
      vim.fn.mkdir(ltex_test_dir, "p")
      patch(vim.fn, "stdpath", function(name)
        if name == "data" then return ltex_test_dir end
        return orig_stdpath(name)
      end)
      patch(package.loaded, "notes.lsp.utils", nil)
    end,
    post_case = function()
      patch(vim.fn, "stdpath", orig_stdpath)
      patch(package.loaded, "notes.lsp.utils", orig_ltex_data)
      vim.fn.delete(ltex_test_dir, "rf")
    end,
  },
})

T["ltex commands"]["addToDictionary sends didChangeConfiguration"] = function()
  local lsp_config = load_ltex()
  local client = attach(lsp_config)

  local before = #client.notified
  run_ltex("_ltex.addToDictionary", { words = { ["en-US"] = { "testword" } } })

  local after_calls = vim.iter(client.notified):filter(is_configuration):totable()

  eq(#after_calls > before, true)
end

T["ltex commands"]["reload_settings does not send languages to ltex"] = function()
  local lsp_config = load_ltex()
  lsp_config.settings.ltex.languages = { "en-US", "pt-BR" }
  local client = attach(lsp_config)

  run_ltex("_ltex.addToDictionary", { words = { ["en-US"] = { "testword" } } })

  local notif = vim.iter(client.notified):filter(is_configuration):totable()

  eq(notif[1].params.settings.languages, nil)
end

vim
  .iter({
    { cmd = "_ltex.disableRules", arg = "ruleIds", val = "RULE_X", msg = "RULE_X" },
    { cmd = "_ltex.hideFalsePositives", arg = "falsePositives", val = "fp-string", msg = "en%-US" },
    { cmd = "_ltex.addToDictionary", arg = "words", val = "testword", msg = "testword" },
  })
  :each(
    ---@param c {cmd: string, arg: string, val: string, msg: string}
    function(c)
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
    end
  )

T["ltex commands"]["disableRules sends didChangeConfiguration"] = function()
  local lsp_config = load_ltex()
  local client = attach(lsp_config)

  local before = #client.notified
  run_ltex("_ltex.disableRules", { ruleIds = { ["en-US"] = { "RULE_X" } } })

  local after_calls = vim.iter(client.notified):filter(is_configuration):totable()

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
    vim.iter(pairs(read_data)):each(function(category, data)
      if path and path:find(category) then content = vim.fn.json_encode(data) end
    end)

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

return T
