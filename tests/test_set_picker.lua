local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality

local child, T = utils.new_child_set()

T["set_picker"] = new_set()

T["set_picker"]["defaults to the native picker when mini.pick exists"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)

  eq(child.lua_get([[require("notes.config").picker == require("notes.picker").native]]), true)
end

T["set_picker"]["accepts a custom backend and preserves the original window"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, { ["note.md"] = "custom note" })
  ---@type {setup: string|userdata, first: string, second: string, grep: string}
  local result = child.lua(
    [[
    local dir = ...
    local choice
    local custom = {
      files = function(items, root, callback)
        assert(root == dir and items[1] == "note.md")
        choice = function() callback(items[1]) end
      end,
      grep = function(root, glob, callback)
        assert(root == dir and glob == "*.md")
        choice = function() callback({ path = root .. "/note.md", lnum = 1 }) end
      end,
    }
    vim.ui.select = function() error("custom backend was not used") end
    local notes = require("notes")
    local err = notes.setup({ path = dir, picker = custom, lsp = false })
    if err then return { setup = err, first = "", second = "", grep = "" } end
    local origin = vim.api.nvim_get_current_win()
    notes.search()
    assert(choice)
    vim.cmd("vnew")
    local other = vim.api.nvim_get_current_win()
    choice()
    local first = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin))
    local second = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other))
    assert(not notes.set_picker(custom))
    vim.api.nvim_set_current_win(origin)
    notes.grep()
    assert(choice)
    choice()
    return { setup = vim.NIL, first = first, second = second, grep = vim.api.nvim_buf_get_name(0) }
  ]],
    { dir }
  )
  eq(result.setup, vim.NIL)
  eq(result.first, vim.fs.joinpath(dir, "note.md"))
  eq(result.second, "")
  eq(result.grep, vim.fs.joinpath(dir, "note.md"))
end

T["set_picker"]["handles a cancelled custom choice"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, { ["note.md"] = "note" })
  ---@type {ok: boolean, current: string}
  local result = child.lua(
    [[
    local dir = ...
    local custom = {
      files = function(_, _, callback) callback(nil) end,
      grep = function(_, _, callback) callback(nil) end,
    }
    assert(not require("notes").setup({ path = dir, picker = custom, lsp = false }))
    local ok = pcall(function()
      require("notes").search()
      require("notes").grep()
    end)
    return { ok = ok, current = vim.api.nvim_buf_get_name(0) }
  ]],
    { dir }
  )
  eq(result, { ok = true, current = "" })
end

T["set_picker"]["ignores a custom choice after its window closes"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, { ["note.md"] = "note" })
  ---@type {ok: boolean, current: string}
  local result = child.lua(
    [[
    local dir = ...
    local choice
    local custom = {
      files = function(items, _, callback) choice = function() callback(items[1]) end end,
      grep = function() end,
    }
    assert(not require("notes").setup({ path = dir, picker = custom, lsp = false }))
    local origin = vim.api.nvim_get_current_win()
    require("notes").search()
    vim.cmd("vnew")
    vim.api.nvim_win_close(origin, true)
    local ok = pcall(choice)
    return { ok = ok, current = vim.api.nvim_buf_get_name(0) }
  ]],
    { dir }
  )
  eq(result, { ok = true, current = "" })
end

T["set_picker"]["returns picker load errors and keeps the current picker"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir, "native")
  ---@type {ok: boolean, err: string|userdata, same: boolean}
  local result = child.lua([[
    local notes, config = require("notes"), require("notes.config")
    local previous, loaded, preload = config.picker, package.loaded["notes.picker"], package.preload["notes.picker"]
    package.loaded["notes.picker"] = nil
    package.preload["notes.picker"] = function() error("picker load failed") end
    local ok, err = pcall(notes.set_picker, "mini")
    package.loaded["notes.picker"], package.preload["notes.picker"] = loaded, preload
    return { ok = ok, err = err or vim.NIL, same = config.picker == previous }
  ]])

  assert(type(result) == "table")
  eq(result.ok, true)
  local err = result.err
  eq(type(err), "string")
  assert(type(err) == "string")
  eq(err:find("picker load failed", 1, true) ~= nil, true)
  eq(result.same, true)
end

T["set_picker"]["swaps to mini"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  child.lua([[require("notes").set_picker("mini")]])

  eq(child.lua_get([[type(require('notes.config').picker) == "table" and type(require('notes.config').picker.files) == "function"]]), true)
end

T["set_picker"]["unknown name sets picker to nil"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  child.lua([[require("notes").set_picker("nonexistent")]])

  eq(child.lua_get("require('notes.config').picker == nil"), true)
end

T["set_picker"]["swap affects subsequent picker.files call"] = function()
  local temp_dir = utils.temp_dir()
  utils.create_note_files(child, temp_dir, { ["a.md"] = "x", ["b.md"] = "y" })

  utils.setup(child, temp_dir, "native")
  utils.mock.select(child)

  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))
  local first_items = utils.mock.select_items(child)

  eq(#first_items, 2)

  child.lua([[require("notes").set_picker("nonexistent")]])
  utils.mock.select(child)
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))
  local second_items = utils.mock.select_items(child)

  eq(#second_items, 2)
end

return T
