local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local p = utils.patterns

local child, T = utils.new_child_set()

T["native files"] = new_set()

T["native files"]["opens a note with Neovim's default selector"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, { ["note.md"] = "note" })
  ---@type string
  local path = child.lua(
    [[
    local dir = ...
    assert(not require("notes").setup({ path = dir, lsp = false }))
    vim.api.nvim_feedkeys(vim.keycode("1<CR>"), "t", false)
    require("notes").search()
    local target = vim.fs.joinpath(dir, "note.md")
    assert(vim.wait(5000, function() return vim.api.nvim_buf_get_name(0) == target end))
    return vim.api.nvim_buf_get_name(0)
  ]],
    { dir }
  )
  eq(path, vim.fs.joinpath(dir, "note.md"))
end

T["native files"]["lists .md files only"] = function()
  local temp_dir = utils.temp_dir()

  utils.create_note_files(child, temp_dir, {
    ["a.md"] = "content a",
    ["b.md"] = "content b",
    ["c.txt"] = "content c",
  })

  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 2)
  eq(items[1]:match(p.md_end) ~= nil, true)
  eq(items[2]:match(p.md_end) ~= nil, true)
end

T["native files"]["lists notes in subdirectories"] = function()
  local temp_dir = utils.temp_dir()

  utils.create_note_files(child, temp_dir, {
    ["top.md"] = "top",
    ["journal/day.md"] = "day",
  })

  utils.mock.select(child)
  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 2)
  ---@param path string
  ---@return string
  local function basename(path) return vim.fs.basename(path) end
  local names = vim.iter(items):map(basename):totable()

  eq(vim.list_contains(names, "day.md"), true)
end

T["native files"]["excludes hidden notes and hidden directory descendants"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, {
    ["visible.md"] = "visible",
    ["nested/visible.md"] = "visible",
    [".hidden.md"] = "hidden",
    ["nested/.hidden.md"] = "hidden",
    [".private/deep/note.md"] = "hidden",
    ["nested/.private/note.md"] = "hidden",
  })
  utils.mock.select(child)
  utils.setup(child, dir, "native")
  child.lua([[require("notes").search()]])

  eq(utils.mock.select_items(child), { "nested/visible.md", "visible.md" })
end

T["native files"]["searches visible notes within an explicitly selected hidden root"] = function()
  local parent = utils.temp_dir()
  local dir = vim.fs.joinpath(parent, ".notes")
  utils.create_note_files(child, dir, { ["visible.md"] = "visible", [".hidden.md"] = "hidden" })
  utils.mock.select(child)
  utils.setup(child, dir, "native")
  child.lua([[require("notes").search()]])

  eq(utils.mock.select_items(child), { "visible.md" })
end

T["native files"]["finds deeply nested notes"] = function()
  local dir = utils.temp_dir()
  ---@param n integer
  ---@return string
  local function part(n) return "d" .. n end
  local nested = table.concat(vim.iter(vim.fn.range(1, 12)):map(part):totable(), "/") .. "/deep.md"
  utils.create_note_files(child, dir, { [nested] = "deep" })
  utils.mock.select(child)
  utils.setup(child, dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], dir))

  eq(utils.mock.select_items(child), { nested })
end

T["native files"]["returns relative paths for absolute, relative, tilde and trailing-slash directories"] = function()
  local root = utils.temp_dir()
  local directory = vim.fs.joinpath(root, "notes : set")
  utils.create_note_files(child, directory, { ["nested folder/a:b.md"] = "one", ["z.md"] = "two" })

  ---@type string[][]
  local results = child.lua(
    [[
    local root, directory = ...
    vim.env.HOME = root
    vim.cmd.cd(root)
    local list = require("notes.picker.utils").list_md_files
    return { list(directory), list(directory .. "/"), list("notes : set"), list("~/notes : set") }
  ]],
    { root, directory }
  )

  local expected = { "nested folder/a:b.md", "z.md" }
  eq(results, { expected, expected, expected, expected })
end

T["native files"]["returns paths relative to the filesystem root"] = function()
  ---@type string[]
  local result = child.lua([[
    vim.fs.dir = function(path)
      assert(path == "/")
      local entries = { "z.md", "nested/a.md" }
      local index = 0
      return function()
        index = index + 1
        if entries[index] then return entries[index], "file" end
      end
    end
    return require("notes.picker.utils").list_md_files("/")
  ]])

  eq(result, { "nested/a.md", "z.md" })
end

T["native files"]["opens a filename containing a numeric colon"] = function()
  local temp_dir = utils.temp_dir()
  local path = vim.fs.joinpath(temp_dir, "report:12:old.md")
  child.lua(string.format([[vim.fn.writefile({ 'note' }, %q)]], path))
  utils.setup(child, temp_dir, "native")
  child.lua([[vim.ui.select = function(items, _, callback) callback(items[1]) end]])

  child.lua(string.format([[require('notes.picker').files(%q)]], temp_dir))
  child.lua([[local path = ...; assert(vim.wait(1000, function() return vim.api.nvim_buf_get_name(0) == path end))]], { path })

  eq(child.lua_get("vim.api.nvim_buf_get_name(0)"), path)
end

T["native files"]["preserves a modified buffer when hidden is disabled"] = function()
  local temp_dir = utils.temp_dir()
  local path = vim.fs.joinpath(temp_dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ 'target' }, %q)]], path))
  ---@type {current: integer, original: integer, lines: string[], modified: boolean}
  local result = child.lua(string.format(
    [[
      vim.o.hidden = false
      vim.cmd("enew")
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
      vim.notify = function() end
      require("notes.utils").edit(%q)
      return { current = vim.api.nvim_get_current_buf(), original = buf, lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false), modified = vim.bo[buf].modified }
    ]],
    path
  ))

  assert(type(result) == "table")
  eq(result.current, result.original)
  eq(result.lines, { "unsaved" })
  eq(result.modified, true)
end

T["native files"]["opens an asynchronous choice in the original window"] = function()
  local dir = utils.temp_dir()
  local path = vim.fs.joinpath(dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ "note" }, %q)]], path))
  utils.setup(child, dir, "native")
  ---@type {original: string, other: string}
  local result = child.lua(string.format(
    [[
      local choose
      vim.ui.select = function(items, _, callback) choose = function() callback(items[1]) end end
      local origin = vim.api.nvim_get_current_win()
      require("notes").search(%q)
      assert(vim.wait(1000, function() return choose ~= nil end))
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      choose()
      return { original = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin)), other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)) }
    ]],
    dir
  ))

  eq(result, { original = path, other = "" })
end

T["native files"]["ignores a choice when the original window closes"] = function()
  local dir = utils.temp_dir()
  local path = vim.fs.joinpath(dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ "note" }, %q)]], path))
  utils.setup(child, dir, "native")
  ---@type {ok: boolean, other: string}
  local result = child.lua(string.format(
    [[
      local choose
      vim.ui.select = function(items, _, callback) choose = function() callback(items[1]) end end
      local origin = vim.api.nvim_get_current_win()
      require("notes").search(%q)
      assert(vim.wait(1000, function() return choose ~= nil end))
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      vim.api.nvim_win_close(origin, true)
      local ok = pcall(choose)
      return { ok = ok, other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)) }
    ]],
    dir
  ))

  assert(type(result) == "table")
  eq(result, { ok = true, other = "" })
end

T["native files"]["empty dir shows empty list"] = function()
  local temp_dir = utils.temp_dir()

  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 0)
end

T["native files"]["deferred selection opens in the original window"] = function()
  ---@type {deferred: boolean, in_original: boolean}
  local result = child.lua([[
    local original = vim.api.nvim_get_current_win()
    local selected, selector_window = false, nil
    vim.ui.select = function(_, _, callback)
      selector_window = vim.api.nvim_get_current_win()
      selected = true
      callback(nil)
    end
    require("notes.picker.native").files({ "note.md" }, "/notes", function() end)
    local deferred = not selected
    vim.cmd("vnew")
    assert(vim.wait(1000, function() return selected end))
    return { deferred = deferred, in_original = selector_window == original }
  ]])
  eq(result, { deferred = true, in_original = true })
end

T["native files"]["skips selection when the original window closes before it opens"] = function()
  ---@type integer
  local calls = child.lua([[
    local original = vim.api.nvim_get_current_win()
    local calls, task = 0, nil
    vim.ui.select = function(_, _, callback) calls = calls + 1; callback(nil) end
    local run = vim.async.run
    vim.async.run = function(...) task = run(...); return task end
    require("notes.picker.native").files({ "note.md" }, "/notes", function() end)
    vim.async.run = run
    vim.cmd("vnew")
    vim.api.nvim_win_close(original, true)
    task:wait(1000)
    return calls
  ]])
  eq(calls, 0)
end

T["native grep"] = new_set()

T["native grep"]["deferred input opens in the original window"] = function()
  ---@type {deferred: boolean, in_original: boolean}
  local result = child.lua([[
    local original = vim.api.nvim_get_current_win()
    local prompted, prompt_window = false, nil
    vim.ui.input = function(_, callback)
      prompt_window = vim.api.nvim_get_current_win()
      prompted = true
      callback(nil)
    end
    require("notes.picker.native").grep("/notes", "*.md", function() end)
    local deferred = not prompted
    vim.cmd("vnew")
    assert(vim.wait(1000, function() return prompted end))
    return { deferred = deferred, in_original = prompt_window == original }
  ]])
  eq(result, { deferred = true, in_original = true })
end

T["native grep"]["skips input when the original window closes before it opens"] = function()
  ---@type integer
  local calls = child.lua([[
    local original = vim.api.nvim_get_current_win()
    local calls, task = 0, nil
    vim.ui.input = function(_, callback) calls = calls + 1; callback(nil) end
    local run = vim.async.run
    vim.async.run = function(...) task = run(...); return task end
    require("notes.picker.native").grep("/notes", "*.md", function() end)
    vim.async.run = run
    vim.cmd("vnew")
    vim.api.nvim_win_close(original, true)
    task:wait(1000)
    return calls
  ]])
  eq(calls, 0)
end

T["native grep"]["finds matching file"] = function()
  local temp_dir = utils.temp_dir()

  child.lua(string.format([[vim.fn.writefile({ "hello world", "this is a test" }, %q .. "/test.md")]], temp_dir))

  utils.mock.input(child, "hello")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native grep"]["opens a match whose filename contains a numeric colon"] = function()
  local temp_dir = utils.temp_dir()
  local path = vim.fs.joinpath(temp_dir, "report:12:old.md")
  child.lua(string.format([[vim.fn.writefile({ "first", "needle" }, %q)]], path))
  utils.mock.input(child, "needle")
  child.lua([[vim.ui.select = function(items, _, callback) callback(items[1]) end]])
  utils.setup(child, temp_dir, "native")

  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))
  child.lua(string.format([[vim.wait(3000, function() return vim.api.nvim_buf_get_name(0) == %q end)]], path))

  eq(child.lua_get("vim.api.nvim_buf_get_name(0)"), path)
  eq(child.lua_get("vim.api.nvim_win_get_cursor(0)[1]"), 2)
end

T["native grep"]["shows no matches for absent pattern"] = function()
  local temp_dir = utils.temp_dir()

  child.lua(string.format([[vim.fn.writefile({ "hello world" }, %q .. "/test.md")]], temp_dir))

  utils.mock.notify(child)
  utils.mock.input(child, "ZZXYZWQXYZXYZQ")

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  child.lua([[vim.wait(3000, function() return _G.mocked_notify[1] ~= nil end)]])
  local notified = utils.mock.notify_message(child)

  eq(notified, "No matches found")
end

T["native grep"]["excludes hidden notes even when ripgrep enables hidden files"] = function()
  local root = utils.temp_dir()
  local dir = vim.fs.joinpath(root, ".notes")
  utils.create_note_files(child, dir, {
    ["visible.md"] = "needle",
    ["nested/visible.md"] = "needle",
    [".hidden.md"] = "needle",
    [".private/note.md"] = "needle",
  })
  local config = vim.fs.joinpath(root, "rg.conf")
  vim.fn.writefile({ "--hidden" }, config)

  ---@type string[]
  local paths = child.lua(
    [[
    local dir, config = ...
    vim.env.RIPGREP_CONFIG_PATH = config
    local items
    require("notes.picker.utils").rg(dir, "*.md", "needle", function(matches) items = matches end)
    assert(vim.wait(3000, function() return items ~= nil end))
    return vim.iter(items):map(function(item) return vim.fs.relpath(dir, item.path) end):totable()
  ]],
    { dir, config }
  )

  table.sort(paths)
  eq(paths, { "nested/visible.md", "visible.md" })
end

T["native grep"]["ignores invalid line numbers from ripgrep"] = function()
  ---@type NotesGrepMatch[]
  local matches = child.lua([[
    local output = "/notes/zero.md" .. string.char(0) .. "0:zero\n"
      .. "/notes/huge.md" .. string.char(0) .. "999999999999999999999999999999999999:huge\n"
      .. "/notes/good.md" .. string.char(0) .. "2:good\n"
    local selected
    vim.system = function(_, _, callback) callback({ code = 0, stdout = output }); return {} end
    require("notes.picker.utils").rg("/notes", "*.md", "test", function(items) selected = items end)
    assert(vim.wait(3000, function() return selected ~= nil end))
    return selected
  ]])
  assert(vim.islist(matches))
  eq(matches, { { path = "/notes/good.md", lnum = 2, text = "good" } })
end

T["native grep"]["preserves match order and empty text around blank output lines"] = function()
  ---@type NotesGrepMatch[]
  local matches = child.lua([[
    local selected
    local output = "\n/notes/a.md" .. string.char(0) .. "1:\n\n/notes/b.md" .. string.char(0) .. "2:second"
    vim.system = function(_, _, callback) callback({ code = 0, stdout = output }); return {} end
    require("notes.picker.utils").rg("/notes", "*.md", "test", function(items) selected = items end)
    assert(vim.wait(3000, function() return selected ~= nil end))
    return selected
  ]])

  eq(matches, { { path = "/notes/a.md", lnum = 1, text = "" }, { path = "/notes/b.md", lnum = 2, text = "second" } })
end

T["native grep"]["handles a pattern that starts with a dash"] = function()
  local temp_dir = utils.temp_dir()

  child.lua(string.format([[vim.fn.writefile({ "-foo bar" }, %q .. "/dash.md")]], temp_dir))

  utils.mock.input(child, "-foo")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native grep"]["handles regex special characters literally"] = function()
  local temp_dir = utils.temp_dir()

  child.lua(string.format([[vim.fn.writefile({ "(special chars)" }, %q .. "/special.md")]], temp_dir))

  utils.mock.input(child, "(special")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native files"]["results are sorted alphabetically"] = function()
  local temp_dir = utils.temp_dir()

  utils.create_note_files(child, temp_dir, {
    ["c.md"] = "c",
    ["a.md"] = "a",
    ["b.md"] = "b",
  })

  utils.mock.select(child)
  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 3)
  eq(vim.fs.basename(items[1]), "a.md")
  eq(vim.fs.basename(items[2]), "b.md")
  eq(vim.fs.basename(items[3]), "c.md")
end

local choice_cases = new_set() ---@type table<string, fun()>
T["on_choice"] = choice_cases

---@param input string|nil
---@return string[][]
local capture_on_choice = function(input)
  utils.mock.cmd(child)
  if input then
    child.lua(string.format([[require("notes.picker.utils").on_choice(%q)]], input))
  else
    child.lua([[require("notes.picker.utils").on_choice(nil)]])
  end

  ---@type string[][]
  local commands = child.lua([[
    return vim.iter(_G.mocked_cmds):map(function(c) return { c.cmd, c.args and c.args[1] } end):totable()
  ]])
  assert(vim.islist(commands))
  return commands
end

vim
  .iter({
    { name = "returns early on nil", input = nil, expected = {} },
    { name = "opens file at line when format is file:lnum:", input = "foo.md:42:matched text", expected = { { "edit", "foo.md" } } },
    { name = "opens file when format is bare path", input = "just/a/path.md", expected = { { "edit", "just/a/path.md" } } },
    { name = "path with non-numeric lnum falls back to bare path", input = "foo.md:notanumber:", expected = { { "edit", "foo.md:notanumber:" } } },
    { name = "rejects line 0", input = "foo.md:0:text", expected = {} },
  })
  :each(
    ---@param case {name: string, input: string|nil, expected: string[][]}
    function(case)
      choice_cases[case.name] = function()
        local cmds = capture_on_choice(case.input)

        eq(cmds, case.expected)
      end
    end
  )

T["on_choice"]["rejects invalid structured line numbers"] = function()
  ---@type {calls: table[], results: boolean[]}
  local result = child.lua([[
    local calls = {}
    vim.api.nvim_cmd = function(command) table.insert(calls, command) end
    local choose = require("notes.picker.utils").on_choice
    local results = {}
    vim.iter({ 0, -1, 1.5, math.huge, "2" }):each(function(line)
      local ok = pcall(choose, { path = "note.md", lnum = line })
      table.insert(results, ok)
    end)
    return { calls = calls, results = results }
  ]])

  assert(type(result) == "table")
  eq(result.calls, {})
  eq(result.results, { true, true, true, true, true })
end

local mini_cases = new_set() ---@type table<string, fun()>
T["mini backend"] = mini_cases

T["mini backend"]["excludes hidden notes from file choices"] = function()
  local dir = utils.temp_dir()
  utils.create_note_files(child, dir, { ["visible.md"] = "ok", [".hidden.md"] = "hidden", [".private/note.md"] = "hidden" })
  utils.mock_mini_pick(child)
  utils.setup(child, dir, "mini")
  child.lua([[require("notes").search()]])

  eq(child.lua_get("_G.captured_start_items"), { "visible.md" })
end

vim.iter({ "files", "grep" }):each(function(mode)
  mini_cases["ignores " .. mode .. " choices after the original window closes"] = function()
    local dir = utils.temp_dir()
    utils.create_note_files(child, dir, { ["note.md"] = "needle" })
    utils.mock_mini_pick(child)
    utils.setup(child, dir, "mini")
    ---@type {ok: boolean, other: string}
    local result = child.lua(
      [[
      local dir, mode = ...
      local original = vim.api.nvim_get_current_win()
      local picker = require("notes.picker")
      if mode == "files" then picker.files(dir) else picker.grep(dir) end
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      vim.api.nvim_win_close(original, true)
      local choice = mode == "files" and "note.md" or ("note.md" .. string.char(0) .. "1" .. string.char(0) .. "1" .. string.char(0) .. "needle")
      local ok = pcall(_G.captured_choose, choice)
      return { ok = ok, other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)) }
    ]],
      { dir, mode }
    )

    eq(result, { ok = true, other = "" })
  end
end)

T["mini backend"]["live grep excludes hidden notes with real ripgrep"] = function()
  local root = utils.temp_dir()
  local dir = vim.fs.joinpath(root, ".notes")
  utils.create_note_files(child, dir, {
    ["visible.md"] = "needle",
    ["nested/visible.md"] = "needle",
    [".hidden.md"] = "needle",
    [".private/note.md"] = "needle",
  })
  local config = vim.fs.joinpath(root, "rg.conf")
  vim.fn.writefile({ "--hidden" }, config)

  ---@type string[]
  local paths = child.lua(
    [[
    local dir, config = ...
    vim.env.RIPGREP_CONFIG_PATH = config
    local pick = require("mini.pick")
    pick.setup()
    local items
    vim.async.run(function()
      vim.async.sleep(100)
      pick.set_picker_query({ "n", "e", "e", "d", "l", "e" })
      vim.wait(5000, function()
        items = pick.get_picker_items()
        return items and #items >= 2
      end, 25)
      pick.stop()
    end):raise_on_error()
    require("notes.picker.mini").grep(dir, "*.md", function() end)
    assert(items, "mini.pick did not return grep results")
    return vim.iter(items):map(function(item) return item:match("^(.-)%z") end):totable()
  ]],
    { dir, config }
  )

  table.sort(paths)
  eq(paths, { "nested/visible.md", "visible.md" })
end

T["mini backend"]["opens a match whose filename contains a numeric colon"] = function()
  local temp_dir = utils.temp_dir()
  local path = vim.fs.joinpath(temp_dir, "report:12:old.md")
  child.lua(string.format([[vim.fn.writefile({ "first", "needle" }, %q)]], path))
  utils.mock_mini_pick(child)
  utils.setup(child, temp_dir, "mini")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local item = "report:12:old.md\0" .. "2\0" .. "1\0" .. "needle"
  child.lua(string.format([[_G.captured_choose(%q)]], item))

  eq(child.lua_get("vim.api.nvim_buf_get_name(0)"), path)
  eq(child.lua_get("vim.api.nvim_win_get_cursor(0)[1]"), 2)
end

T["mini backend"]["grep turns NUL items into path:line: choices"] = function()
  local temp_dir = utils.temp_dir()
  child.lua(string.format([[vim.fn.writefile({ "hello" }, %q .. "/nested.md")]], temp_dir))

  utils.mock_mini_pick(child)
  utils.setup(child, temp_dir, "mini")
  utils.mock.cmd(child)

  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local item = "nested.md\0" .. "1\0" .. "1\0" .. "hello"
  child.lua(string.format([[_G.captured_choose(%q)]], item))
  local cmd = child.lua_get("_G.mocked_cmds[1]") ---@type {args: string[]}
  assert(type(cmd) == "table" and vim.islist(cmd.args))
  local expected = vim.fs.joinpath(temp_dir, "nested.md")

  eq(cmd.args[1], expected)
end

T["native grep"]["runs the input and selection workflow in an async task"] = function()
  ---@type {tasks: integer, selected: boolean}
  local result = child.lua([[
    local async = vim.async
    local run = async.run
    local tasks = 0
    async.run = function(...)
      tasks = tasks + 1
      return run(...)
    end
    local selected = false
    vim.ui.input = function(_, callback) callback("needle") end
    vim.ui.select = function(items, _, callback) callback(items[1]) end
    vim.system = function(_, _, callback)
      callback({ code = 0, stdout = "/notes/a.md" .. string.char(0) .. "2:needle\n" })
      return {}
    end
    require("notes.picker.native").grep("/notes", "*.md", function(item) selected = item ~= nil end)
    assert(vim.wait(1000, function() return selected end))
    async.run = run
    return { tasks = tasks, selected = selected }
  ]])
  eq(result, { tasks = 2, selected = true })
end

T["native grep"]["handles a fast process callback safely"] = function()
  ---@type {calls: integer, fast: boolean, buffer: integer, choice: NotesGrepMatch|nil}
  local result = child.lua([[
    local calls, fast, buffer, choice = 0, true, -1, nil
    vim.ui.input = function(_, callback) callback("needle") end
    vim.ui.select = function(items, _, callback) callback(items[1]) end
    vim.system = function(_, _, callback)
      local timer = assert(vim.uv.new_timer())
      timer:start(0, 0, function()
        timer:stop()
        timer:close()
        callback({ code = 0, stdout = "/notes/a.md" .. string.char(0) .. "2:needle\n" })
      end)
      return {}
    end
    require("notes.picker.native").grep("/notes", "*.md", function(value)
      calls = calls + 1
      fast = vim.in_fast_event()
      buffer = vim.api.nvim_get_current_buf()
      choice = value
    end)
    assert(vim.wait(1000, function() return calls == 1 end))
    return { calls = calls, fast = fast, buffer = buffer, choice = choice }
  ]])
  eq(result.calls, 1)
  eq(result.fast, false)
  assert(result.buffer > 0)
  eq(result.choice, { path = "/notes/a.md", lnum = 2, text = "needle" })
end

T["native grep"]["does not block while ripgrep runs"] = function()
  ---@type {returned: boolean, pending: boolean, selected: NotesGrepMatch[]|nil}
  local result = child.lua([[
    local finish, selected
    vim.ui.input = function(_, cb) cb("needle") end
    vim.ui.select = function(items) selected = items end
    vim.system = function(_, _, callback)
      finish = callback
      return { wait = function() error("grep blocked") end }
    end
    local ok = pcall(require("notes.picker.native").grep, "/notes", "*.md", function() end)
    assert(vim.wait(1000, function() return finish ~= nil end))
    local pending = selected == nil
    finish({ code = 0, stdout = "/notes/a.md" .. string.char(0) .. "2:needle\n" })
    assert(vim.wait(1000, function() return selected ~= nil end))
    return { returned = ok, pending = pending, selected = selected }
  ]])

  assert(type(result) == "table")
  eq(result, { returned = true, pending = true, selected = { { path = "/notes/a.md", lnum = 2, text = "needle" } } })
end

T["native grep"]["handles cancellation and process failures"] = function()
  ---@type {calls: integer, messages: string[]}
  local result = child.lua([[
    local grep = require("notes.picker.native").grep
    local messages, calls, cancelled = {}, 0, false
    vim.notify = function(message) table.insert(messages, message) end
    vim.ui.select = function() error("unexpected picker") end
    vim.ui.input = function(_, callback) cancelled = true; callback(nil) end
    vim.system = function()
      calls = calls + 1
      error("unexpected process")
    end
    grep("/notes", "*.md", function() end)
    assert(vim.wait(1000, function() return cancelled end))
    vim.ui.input = function(_, callback) callback("needle") end
    vim.system = function(_, _, callback)
      calls = calls + 1
      callback({ code = 1 })
      return {}
    end
    grep("/notes", "*.md", function() end)
    assert(vim.wait(1000, function() return #messages == 1 end))
    vim.system = function(_, _, callback)
      calls = calls + 1
      callback({ code = 2 })
      return {}
    end
    grep("/notes", "*.md", function() end)
    assert(vim.wait(1000, function() return #messages == 2 end))
    vim.system = function()
      calls = calls + 1
      error("spawn failure")
    end
    grep("/notes", "*.md", function() end)
    assert(vim.wait(1000, function() return #messages == 3 end))
    return { calls = calls, messages = messages }
  ]])

  assert(type(result) == "table")
  eq(result.calls, 3)
  eq(result.messages[1], "No matches found")
  eq(result.messages[2], "Grep failed: exit code 2")
  eq(result.messages[3]:find("spawn failure", 1, true) ~= nil, true)
end

T["native grep"]["does not start a search after the original window closes"] = function()
  ---@type {calls: integer, current: string}
  local result = child.lua([[
    local choose, calls = nil, 0
    vim.ui.input = function(_, callback) choose = callback end
    vim.system = function(_, _, callback)
      calls = calls + 1
      callback({ code = 1 })
      return {}
    end
    local origin = vim.api.nvim_get_current_win()
    local run, task = vim.async.run
    vim.async.run = function(...)
      task = run(...)
      return task
    end
    require("notes.picker.native").grep("/notes", "*.md", function() end)
    vim.async.run = run
    assert(vim.wait(1000, function() return choose ~= nil end))
    vim.cmd("vnew")
    vim.api.nvim_win_close(origin, true)
    choose("needle")
    task:wait(1000)
    return { calls = calls, current = vim.api.nvim_buf_get_name(0) }
  ]])
  eq(result, { calls = 0, current = "" })
end

T["native grep"]["opens an asynchronous choice in the original window"] = function()
  local dir = utils.temp_dir()
  local path = vim.fs.joinpath(dir, "match.md")
  child.lua(string.format([[vim.fn.writefile({ 'first', 'needle' }, %q)]], path))
  ---@type {original: string, other: string, selector_in_original: boolean}
  local result = child.lua(string.format(
    [[
      local finish, selector_window
      vim.ui.input = function(_, callback) callback("needle") end
      vim.ui.select = function(items, _, callback)
        selector_window = vim.api.nvim_get_current_win()
        callback(items[1])
      end
      vim.system = function(_, _, callback)
        finish = callback
        return {}
      end
      local origin = vim.api.nvim_get_current_win()
      require("notes.picker.native").grep(%q, "*.md", require("notes.picker.utils").on_choice)
      assert(vim.wait(1000, function() return finish ~= nil end))
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      finish({ code = 0, stdout = %q .. string.char(0) .. "2:needle\n" })
      assert(vim.wait(1000, function() return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin)) == %q end))
      return { original = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin)), other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)), selector_in_original = selector_window == origin }
    ]],
    dir,
    path,
    path
  ))

  eq(result, { original = path, other = "", selector_in_original = true })
end

return T
