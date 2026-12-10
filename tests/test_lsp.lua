local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local child, T = utils.new_child_set()

local patch = utils.patch
---@return notes.lsp
local function load_notes_lsp() return require("notes.lsp") end
T["lsp setup"] = new_set()

T["notes lsp code actions"] = new_set()

T["notes lsp code actions"]["language action targets its document and leaves spellcheck attached"] = function()
  ---@type {selected: boolean, first: boolean, second: boolean, language: string}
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
      textDocument = { uri = vim.uri.from_buf(first) },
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
  ---@type {started: boolean, code: integer|nil, message: string|nil}
  local result = child.lua([[
    local server = require("notes.lsp")
    local methods = vim.lsp.protocol.Methods
    local started, response = false, nil
    vim.lsp.get_clients = function() return {} end
    vim.lsp.start = function() started = true end
    server.handlers[methods.workspace_executeCommand](
      { command = "notes.pick_language", arguments = { { uri = vim.uri.from_buf(0) } } },
      function(err) response = err end
    )
    return { started = started, code = response and response.code, message = response and response.message }
  ]])

  eq(result, { started = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams, message = "ltex-ls-plus not attached to this buffer" })
end

T["notes lsp code actions"]["language picker warns after LTeX detaches"] = function()
  ---@type {selected: boolean, messages: string[], language: string}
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
  ---@type {ok: boolean, checked: boolean, code: integer|nil}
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

T["notes lsp spellcheck toggle"]["rejects an unknown command without changing clients"] = function()
  ---@type {checked: boolean, started: boolean, code: integer|nil}
  local result = child.lua([[
    local server = require("notes.lsp")
    local checked, started, response = false, false, nil
    vim.lsp.get_clients = function() checked = true; return {} end
    vim.lsp.start = function() started = true end
    server.handlers[vim.lsp.protocol.Methods.workspace_executeCommand](
      { command = "notes.unknown", arguments = {} },
      function(err) response = err end
    )
    return { checked = checked, started = started, code = response and response.code }
  ]])

  eq(result, { checked = false, started = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams })
end

T["notes lsp spellcheck toggle"]["rejects a non-list arguments payload"] = function()
  ---@type {checked: boolean, started: boolean, code: integer|nil}
  local result = child.lua([[
    local server = require("notes.lsp")
    local checked, started, response = false, false, nil
    vim.lsp.get_clients = function() checked = true; return {} end
    vim.lsp.start = function() started = true end
    server.handlers[vim.lsp.protocol.Methods.workspace_executeCommand](
      { command = "notes.toggle_spellcheck", arguments = "not a list" },
      function(err) response = err end
    )
    return { checked = checked, started = started, code = response and response.code }
  ]])

  eq(result, { checked = false, started = false, code = vim.lsp.protocol.ErrorCodes.InvalidParams })
end

T["notes lsp spellcheck toggle"]["rejects a false command argument"] = function()
  ---@type {checked: boolean, code: integer|nil}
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
  ---@type {ok: boolean, checked: boolean, code: integer|nil}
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
  ---@type {a: integer, b: integer}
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
    server.handlers[methods.textDocument_codeAction]({ textDocument = { uri = vim.uri.from_buf(a) } }, function(_, value) actions = value end)
    server.handlers[methods.workspace_executeCommand](actions[1].command, function() end)
    return { a = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = a }), b = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = b }) }
  ]])

  eq(result, { a = 0, b = 1 })
end

T["notes lsp spellcheck toggle"]["starts spellcheck in the requested buffer"] = function()
  ---@type {a: integer, b: integer}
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
    server.handlers[methods.textDocument_codeAction]({ textDocument = { uri = vim.uri.from_buf(a) } }, function(_, value) actions = value end)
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
  local config = vim.lsp.config
  local current_buf = vim.api.nvim_get_current_buf

  patch(vim.lsp, "get_clients", function() return {} end)
  patch(vim.lsp, "config", { ltex_plus = { cmd = { "ltex-ls-plus" } } })
  patch(vim.lsp, "start", function(_, opts) table.insert(started, opts.bufnr) end)
  patch(vim.api, "nvim_get_current_buf", function() return 9 end)

  notes_lsp.handlers[vim.lsp.protocol.Methods.workspace_executeCommand]({ command = "notes.toggle_spellcheck" }, function() end)

  patch(vim.api, "nvim_get_current_buf", current_buf)
  patch(vim.lsp, "start", start)
  patch(vim.lsp, "config", config)
  patch(vim.lsp, "get_clients", get_clients)

  eq(started, { 9 })
end

T["notes lsp code actions"]["returns Pick language when ltex is attached"] = function()
  ---@type lsp.CodeAction[]
  local captured = child.lua([[
    vim.lsp.get_clients = function() return { { name = "ltex_plus" } } end
    local actions
    require("notes.lsp").handlers[vim.lsp.protocol.Methods.textDocument_codeAction]({}, function(_, result) actions = result end)
    return actions
  ]])
  assert(type(captured) == "table")
  eq(#captured, 2)
  ---@param action lsp.CodeAction
  ---@return string
  local function title(action) return action.title end
  local titles = vim.iter(captured):map(title):totable()
  eq(vim.list_contains(titles, "Pick language"), true)
  eq(vim.list_contains(titles, "Disable spellcheck (current: enabled)"), true)
end

T["notes lsp code actions"]["does not return Pick language when ltex is detached"] = function()
  ---@type lsp.CodeAction[]
  local captured = child.lua([[
    vim.lsp.get_clients = function() return {} end
    local actions
    require("notes.lsp").handlers[vim.lsp.protocol.Methods.textDocument_codeAction]({}, function(_, result) actions = result end)
    return actions
  ]])
  assert(type(captured) == "table")
  eq(#captured, 1)
  eq(captured[1].title, "Enable spellcheck (current: disabled)")
end

T["lsp setup"]["reconfiguration replaces and removes filetype hooks"] = function()
  local dir = utils.temp_dir()
  ---@type integer[]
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
  ---@type {calls: integer, code: integer|nil}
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

local dispatch_cases = new_set() ---@type table<string, fun()>
T["LSP dispatch responses"] = dispatch_cases
vim.iter({ "twice", "then throw" }):each(function(kind)
  dispatch_cases["sends at most one response: " .. kind] = function()
    local lsp_utils = require("notes.lsp.utils")
    local calls = 0
    ---@type table<string, NotesLspHandler>
    local handlers = {
      test = function(_, callback)
        assert(callback)
        callback(nil, {})
        if kind == "twice" then
          callback(nil, {})
        else
          error("after response")
        end
      end,
    }
    local notified = 0
    local original = vim.notify
    patch(vim, "notify", function() notified = notified + 1 end)
    local handled = lsp_utils.dispatch(handlers, "test", nil, function() calls = calls + 1 end)
    patch(vim, "notify", original)
    eq(handled, true)
    eq(calls, 1)
    eq(notified, kind == "then throw" and 1 or 0)
  end
end)

T["LTeX command entries copy the supplied language lists"] = function()
  local lsp_utils = require("notes.lsp.utils")
  local words = { "one", "two" }
  local command = { title = "Add", command = "_ltex.addToDictionary", arguments = { { words = { ["en-US"] = words } } } }
  local entries = assert(lsp_utils.command_entries(command, "words"))

  words[1] = "changed"
  entries["en-US"][2] = "changed"

  eq(entries["en-US"][1], "one")
  eq(words[2], "two")
end

return T
