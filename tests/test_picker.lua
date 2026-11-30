local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local p = utils.patterns

local child, T = utils.new_child_set()

T["native files"] = new_set()

T["native files"]["lists .md files only"] = function()
  local temp_dir = utils.create_temp_dir(child)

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
  local temp_dir = utils.create_temp_dir(child)

  utils.create_note_files(child, temp_dir, {
    ["top.md"] = "top",
    ["journal/day.md"] = "day",
  })

  utils.mock.select(child)
  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 2)
  local names = vim.iter(items):map(function(i) return vim.fs.basename(i) end):totable()

  eq(vim.list_contains(names, "day.md"), true)
end

T["native files"]["opens a filename containing a numeric colon"] = function()
  local temp_dir = utils.create_temp_dir(child)
  local path = vim.fs.joinpath(temp_dir, "report:12:old.md")
  child.lua(string.format([[vim.fn.writefile({ 'note' }, %q)]], path))
  utils.setup(child, temp_dir, "native")
  child.lua([[vim.ui.select = function(items, _, callback) callback(items[1]) end]])

  child.lua(string.format([[require('notes.picker').files(%q)]], temp_dir))

  eq(child.lua_get("vim.api.nvim_buf_get_name(0)"), path)
end

T["native files"]["preserves a modified buffer when hidden is disabled"] = function()
  local temp_dir = utils.create_temp_dir(child)
  local path = vim.fs.joinpath(temp_dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ 'target' }, %q)]], path))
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

  eq(result.current, result.original)
  eq(result.lines, { "unsaved" })
  eq(result.modified, true)
end

T["native files"]["opens an asynchronous choice in the original window"] = function()
  local dir = utils.create_temp_dir(child)
  local path = vim.fs.joinpath(dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ "note" }, %q)]], path))
  utils.setup(child, dir, "native")
  local result = child.lua(string.format(
    [[
      local choose
      vim.ui.select = function(items, _, callback) choose = function() callback(items[1]) end end
      local origin = vim.api.nvim_get_current_win()
      require("notes").search(%q)
      assert(choose)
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
  local dir = utils.create_temp_dir(child)
  local path = vim.fs.joinpath(dir, "target.md")
  child.lua(string.format([[vim.fn.writefile({ "note" }, %q)]], path))
  utils.setup(child, dir, "native")
  local result = child.lua(string.format(
    [[
      local choose
      vim.ui.select = function(items, _, callback) choose = function() callback(items[1]) end end
      local origin = vim.api.nvim_get_current_win()
      require("notes").search(%q)
      assert(choose)
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      vim.api.nvim_win_close(origin, true)
      local ok = pcall(choose)
      return { ok = ok, other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)) }
    ]],
    dir
  ))

  eq(result, { ok = true, other = "" })
end

T["native files"]["empty dir shows empty list"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 0)
end

T["native grep"] = new_set()

T["native grep"]["finds matching file"] = function()
  local temp_dir = utils.create_temp_dir(child)

  child.lua(string.format([[vim.fn.writefile({ "hello world", "this is a test" }, %q .. "/test.md")]], temp_dir))

  utils.mock.input(child, "hello")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native grep"]["opens a match whose filename contains a numeric colon"] = function()
  local temp_dir = utils.create_temp_dir(child)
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
  local temp_dir = utils.create_temp_dir(child)

  child.lua(string.format([[vim.fn.writefile({ "hello world" }, %q .. "/test.md")]], temp_dir))

  utils.mock.notify(child)
  utils.mock.input(child, "ZZXYZWQXYZXYZQ")

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  child.lua([[vim.wait(3000, function() return _G.mocked_notify[1] ~= nil end)]])
  local notified = utils.mock.notify_message(child)

  eq(notified, "No matches found")
end

T["native grep"]["handles a pattern that starts with a dash"] = function()
  local temp_dir = utils.create_temp_dir(child)

  child.lua(string.format([[vim.fn.writefile({ "-foo bar" }, %q .. "/dash.md")]], temp_dir))

  utils.mock.input(child, "-foo")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native grep"]["handles regex special characters literally"] = function()
  local temp_dir = utils.create_temp_dir(child)

  child.lua(string.format([[vim.fn.writefile({ "(special chars)" }, %q .. "/special.md")]], temp_dir))

  utils.mock.input(child, "(special")
  utils.mock.select(child)

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["native files"]["results are sorted alphabetically"] = function()
  local temp_dir = utils.create_temp_dir(child)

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

T["on_choice"] = new_set()

local capture_on_choice = function(input)
  utils.mock.cmd(child)
  if input then
    child.lua(string.format([[require("notes.picker.utils").on_choice(%q)]], input))
  else
    child.lua([[require("notes.picker.utils").on_choice(nil)]])
  end

  return child.lua([[
    return vim.iter(_G.mocked_cmds):map(function(c) return { c.cmd, c.args and c.args[1] } end):totable()
  ]])
end

vim
  .iter({
    { name = "returns early on nil", input = nil, expected = {} },
    { name = "opens file at line when format is file:lnum:", input = "foo.md:42:matched text", expected = { { "edit", "foo.md" } } },
    { name = "opens file when format is bare path", input = "just/a/path.md", expected = { { "edit", "just/a/path.md" } } },
    { name = "path with non-numeric lnum falls back to bare path", input = "foo.md:notanumber:", expected = { { "edit", "foo.md:notanumber:" } } },
    { name = "rejects line 0", input = "foo.md:0:text", expected = {} },
  })
  :each(function(case)
    T["on_choice"][case.name] = function()
      local cmds = capture_on_choice(case.input)

      eq(cmds, case.expected)
    end
  end)

T["mini backend"] = new_set()

T["mini backend"]["files calls mini_pick.start with items"] = function()
  local temp_dir = utils.create_temp_dir(child)
  utils.create_note_files(child, temp_dir, { ["a.md"] = "x" })

  utils.mock_mini_pick(child)
  utils.setup(child, temp_dir, "mini")
  utils.mock.select(child)

  child.lua(string.format([[require("notes.picker").files(%q)]], temp_dir))

  eq(child.lua_get("_G.captured_start_name"), "Notes")
  eq(type(child.lua_get("_G.captured_start_items")), "table")
  eq(child.lua_get("_G.captured_start_items")[1], "a.md")
end

T["mini backend"]["grep calls mini_pick.builtin.grep_live"] = function()
  local temp_dir = utils.create_temp_dir(child)

  utils.mock_mini_pick(child)
  utils.setup(child, temp_dir, "mini")
  utils.mock.input(child, "hello")
  utils.mock.select(child)

  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  eq(child.lua_get("_G.captured_globs[1]"), "*.md")
  eq(child.lua_get("_G.captured_cwd"), temp_dir)
end

T["mini backend"]["opens a match whose filename contains a numeric colon"] = function()
  local temp_dir = utils.create_temp_dir(child)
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
  local temp_dir = utils.create_temp_dir(child)
  child.lua(string.format([[vim.fn.writefile({ "hello" }, %q .. "/nested.md")]], temp_dir))

  utils.mock_mini_pick(child)
  utils.setup(child, temp_dir, "mini")
  utils.mock.cmd(child)

  child.lua(string.format([[require("notes.picker").grep(%q)]], temp_dir))

  local item = "nested.md\0" .. "1\0" .. "1\0" .. "hello"
  child.lua(string.format([[_G.captured_choose(%q)]], item))
  local cmd = child.lua_get("_G.mocked_cmds[1]")
  local expected = vim.fs.joinpath(temp_dir, "nested.md")

  eq(cmd.args[1], expected)
end

T["native grep"]["does not block while ripgrep runs"] = function()
  local result = child.lua([[
    local finish, selected
    vim.ui.input = function(_, cb) cb("needle") end
    vim.ui.select = function(items) selected = items end
    vim.system = function(_, _, callback)
      finish = callback
      return { wait = function() error("grep blocked") end }
    end
    local ok = pcall(require("notes.picker.native").grep, "/notes", "*.md", function() end)
    if finish then finish({ code = 0, stdout = "/notes/a.md" .. string.char(0) .. "2:needle\n" }) end
    vim.wait(1000, function() return selected ~= nil end)
    return { returned = ok, selected = selected }
  ]])

  eq(result, { returned = true, selected = { { path = "/notes/a.md", lnum = 2, text = "needle" } } })
end

T["native grep"]["handles cancellation and process failures"] = function()
  local result = child.lua([[
    local grep = require("notes.picker.native").grep
    local messages, calls = {}, 0
    vim.notify = function(message) table.insert(messages, message) end
    vim.ui.select = function() error("unexpected picker") end
    vim.ui.input = function(_, callback) callback(nil) end
    vim.system = function()
      calls = calls + 1
      error("unexpected process")
    end
    grep("/notes", "*.md", function() end)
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
    return { calls = calls, messages = messages }
  ]])

  eq(result.calls, 3)
  eq(result.messages[1], "No matches found")
  eq(result.messages[2], "Grep failed: exit code 2")
  eq(result.messages[3]:find("spawn failure", 1, true) ~= nil, true)
end

T["native grep"]["opens an asynchronous choice in the original window"] = function()
  local dir = utils.create_temp_dir(child)
  local path = vim.fs.joinpath(dir, "match.md")
  child.lua(string.format([[vim.fn.writefile({ 'first', 'needle' }, %q)]], path))
  local result = child.lua(string.format(
    [[
      local finish
      vim.ui.input = function(_, callback) callback("needle") end
      vim.ui.select = function(items, _, callback) callback(items[1]) end
      vim.system = function(_, _, callback)
        finish = callback
        return {}
      end
      local origin = vim.api.nvim_get_current_win()
      require("notes.picker.native").grep(%q, "*.md", require("notes.picker.utils").on_choice)
      vim.cmd("vnew")
      local other = vim.api.nvim_get_current_win()
      finish({ code = 0, stdout = %q .. string.char(0) .. "2:needle\n" })
      vim.wait(1000, function() return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin)) == %q end)
      return { original = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(origin)), other = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(other)) }
    ]],
    dir,
    path,
    path
  ))

  eq(result, { original = path, other = "" })
end

return T
