local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local child, T = utils.new_child_set()

local persistence_cases = new_set() ---@type table<string, fun()>
T["LTeX persistence failures"] = persistence_cases

vim.iter({ "read", "stat", "invalid" }):each(function(failure)
  persistence_cases["LTeX " .. failure .. " failure blocks only the affected category until repair"] = function()
    local root = utils.temp_dir()
    ---@type {ok: boolean, error: string, blocked: boolean, failure: boolean, success_before: boolean, rules: string[], dictionary: string[], notifications: integer}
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
    assert(type(result) == "table")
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
  persistence_cases["LTeX " .. failure .. " failure preserves persisted data"] = function()
    local root = utils.temp_dir()
    ---@type {ok: boolean, error: string, same: boolean, messages: string[], notifications: integer, settings: string[], leftovers: string[]}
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
    assert(type(result) == "table")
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
  local root = utils.temp_dir()
  ---@type {contents: string[], kind: string, notifications: integer, messages: string[]}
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

  assert(type(result) == "table")
  eq(result.contents, { '{"en-US":["old"]}' })
  eq(result.kind, "link")
  eq(result.notifications, 0)
  eq(#result.messages, 1)
  eq(result.messages[1]:find("symlink resolution failed", 1, true) ~= nil, true)
end

T["LTeX persistence preserves symlinks and file permissions"] = function()
  local root = utils.temp_dir()
  ---@type {kind: string, mode: integer, words: string[]}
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

local validation_cases = new_set() ---@type table<string, fun()>
T["LTeX mixed payloads"] = validation_cases
vim
  .iter({
    { command = "_ltex.addToDictionary", key = "words" },
    { command = "_ltex.disableRules", key = "ruleIds" },
    { command = "_ltex.hideFalsePositives", key = "falsePositives" },
  })
  :each(
    ---@param case {command: string, key: string}
    function(case)
      validation_cases["rejects mixed valid and invalid entries for " .. case.command] = function()
        local root = utils.temp_dir()
        ---@type {messages: string[], notifications: integer, files: string[]}
        local result = child.lua(
          [[
      local root, command, key = ...
      local original = vim.fn.stdpath
      vim.fn.stdpath = function(name) return name == "data" and root or original(name) end
      package.loaded["notes.lsp.utils"] = nil
      local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
      local messages, notifications = {}, 0
      local client = { config = config, notify = function() notifications = notifications + 1 end }
      config.on_attach(client)
      vim.notify = function(message) table.insert(messages, message) end
      local entries = { ["en-US"] = {}, ["pt-BR"] = {} }
      local first = next(entries)
      local second = next(entries, first)
      entries[first] = { "valid" }
      entries[second] = { "valid", 3 }
      client.commands[command]({ arguments = { { [key] = entries } } })
      local dir = vim.fs.joinpath(root, "ltex")
      return { messages = messages, notifications = notifications, files = vim.uv.fs_stat(dir) and vim.iter(vim.fs.dir(dir)):totable() or {} }
    ]],
          { root, case.command, case.key }
        )
        eq(#result.messages, 1)
        eq(result.notifications, 0)
        eq(result.files, {})
      end
    end
  )

T["LTeX cleanup failures do not replace the write error"] = function()
  local root = utils.temp_dir()
  ---@type {messages: string[], warnings: string[], contents: string[], notifications: integer}
  local result = child.lua(
    [[
    local root = ...
    local original = vim.fn.stdpath
    vim.fn.stdpath = function(name) return name == "data" and root or original(name) end
    package.loaded["notes.lsp.utils"] = nil
    local dir = vim.fs.joinpath(root, "ltex")
    vim.fn.mkdir(dir, "p")
    local path = vim.fs.joinpath(dir, "dictionary.json")
    vim.fn.writefile({ '{"en-US":["old"]}' }, path)
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    local messages, warnings, notifications = {}, {}, 0
    local client = { config = config, notify = function() notifications = notifications + 1 end }
    config.on_attach(client)
    vim.notify = function(message) table.insert(messages, message) end
    vim.lsp.log.warn = function(message) table.insert(warnings, message) end
    vim.uv.fs_write = function() return nil, "primary write failure", "EIO" end
    local close = vim.uv.fs_close
    vim.uv.fs_close = function(fd) close(fd); return nil, "secondary close failure", "EIO" end
    vim.uv.fs_unlink = function() return nil, "cleanup failure", "EACCES" end
    client.commands["_ltex.addToDictionary"]({ arguments = { { words = { ["en-US"] = { "new" } } } } })
    return { messages = messages, warnings = warnings, contents = vim.fn.readfile(path), notifications = notifications }
  ]],
    { root }
  )
  eq(result.contents, { '{"en-US":["old"]}' })
  eq(result.notifications, 0)
  eq(#result.messages, 1)
  assert(result.messages[1]:find("primary write failure", 1, true))
  eq(#result.warnings, 1)
  assert(result.warnings[1]:find("cleanup failure", 1, true))
end

T["LTeX persistence preserves in-memory languages and disk precedence"] = function()
  local root = utils.temp_dir()
  ---@type {failed: table<string, string[]>, written: table<string, string[]>, contents: table<string, string[]>}
  local result = child.lua(
    [[
    local root = ...
    local stdpath = vim.fn.stdpath
    vim.fn.stdpath = function(name) return name == "data" and root or stdpath(name) end
    package.loaded["notes.lsp.utils"] = nil
    local dir = vim.fs.joinpath(root, "ltex")
    vim.fn.mkdir(dir, "p")
    local path = vim.fs.joinpath(dir, "dictionary.json")
    vim.fn.writefile({ '{"en-US":["disk"]}' }, path)
    local config = assert(loadfile(vim.fs.joinpath(vim.uv.cwd(), "lsp", "ltex_plus.lua")))()
    local client = { config = config, notify = function() end }
    config.on_attach(client)
    config.settings.ltex.dictionary = { ["en-US"] = { "memory" }, ["pt-BR"] = { "retained" } }
    vim.notify = function() end
    local command = { arguments = { { words = { ["en-US"] = { "new" } } } } }
    local write = vim.uv.fs_write
    vim.uv.fs_write = function() return nil, "write failed", "EIO" end
    client.commands["_ltex.addToDictionary"](command)
    vim.uv.fs_write = write
    local failed = vim.deepcopy(config.settings.ltex.dictionary)
    client.commands["_ltex.addToDictionary"](command)
    return { failed = failed, written = config.settings.ltex.dictionary, contents = vim.json.decode(vim.fn.readfile(path)[1]) }
  ]],
    { root }
  )

  eq(result.failed, { ["en-US"] = { "memory" }, ["pt-BR"] = { "retained" } })
  eq(result.written, { ["en-US"] = { "disk", "new" }, ["pt-BR"] = { "retained" } })
  eq(result.contents, result.written)
end

return T
