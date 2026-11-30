local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality

local child, T = utils.new_child_set()

T["integration"] = new_set()

T["integration"]["reports missing setup without throwing or prompting"] = function()
  ---@type {created: boolean, path: string|userdata, error: string|userdata, searched: boolean, grepped: boolean, messages: string[]}
  local result = child.lua([[
    local messages = {}
    vim.notify = function(message) table.insert(messages, message) end
    vim.ui.input = function() error("unexpected prompt") end
    vim.ui.select = function() error("unexpected picker") end
    local notes = require("notes")
    local created, path, err = pcall(require("notes.note").create, "Title")
    local searched = pcall(notes.search)
    local grepped = pcall(notes.grep)
    return { created = created, path = path or vim.NIL, error = err or vim.NIL, searched = searched, grepped = grepped, messages = messages }
  ]])

  assert(type(result) == "table")
  eq(result, {
    created = true,
    path = vim.NIL,
    error = "Notes not configured: run setup() first",
    searched = true,
    grepped = true,
    messages = { "Notes not configured: run setup() first", "Notes not configured: run setup() first", "Notes not configured: run setup() first" },
  })
end

T["integration"]["full create and search flow"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")

  utils.mock.sequential_input(child, { "Integration Test", "test, integration" })

  child.lua([[require("notes").new()]])

  local files = utils.glob_md(child, temp_dir)

  eq(#files, 1)

  local content = utils.read_file(child, files[1])

  eq(content[1], "# Integration Test")
  eq(content[3], "**Tags:** #test, #integration")
end

T["integration"]["cancelling the title creates no note"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  utils.mock.cancel_input(child)
  child.lua([[require("notes").new()]])

  local files = utils.glob_md(child, temp_dir)

  eq(#files, 0)
end

T["integration"]["cancelling the tags creates no note"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  child.lua([[
    local calls = 0
    vim.ui.input = function(_, callback)
      calls = calls + 1
      callback(calls == 1 and "Title only" or nil)
    end
  ]])
  child.lua([[require("notes").new()]])

  local files = utils.glob_md(child, temp_dir)

  eq(#files, 0)
end

T["integration"]["search lists created note"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[vim.fn.writefile({ "# Existing Note", "" }, %q .. "/existing.md")]], temp_dir))

  utils.mock.select(child)

  child.lua(string.format([[require("notes").search(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items, 1)
  eq(items[1]:match("existing.md") ~= nil, true)
end

T["integration"]["grep finds note content"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")
  child.lua(string.format([[vim.fn.writefile({ "unique search term", "" }, %q .. "/searchable.md")]], temp_dir))

  utils.mock.input(child, "unique search term")
  utils.mock.select(child)

  child.lua(string.format([[require("notes").grep(%q)]], temp_dir))

  local items = utils.mock.select_items(child)

  eq(#items > 0, true)
end

T["integration"]["empty title becomes untitled"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir, "native")

  utils.mock.sequential_input(child, { "", "" })

  child.lua([[require("notes").new()]])

  local files = utils.glob_md(child, temp_dir)

  eq(#files, 1)

  local content = utils.read_file(child, files[1])

  eq(content[1], "# untitled")
end

T[":Notes command"] = new_set()

T[":Notes command"]["search invokes picker.files"] = function()
  local temp_dir = utils.temp_dir()
  utils.create_note_files(child, temp_dir, { ["a.md"] = "x" })

  utils.setup(child, temp_dir, "native")
  child.lua([[require("notes")]])
  utils.mock.select(child)

  child.lua([[vim.cmd("Notes search")]])

  local items = utils.mock.select_items(child)

  eq(#items, 1)
  eq(items[1]:match("a.md") ~= nil, true)
end

return T
