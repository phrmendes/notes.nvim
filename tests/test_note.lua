local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local p = utils.patterns

local child, T = utils.new_child_set()

local create_cases = new_set() ---@type table<string, fun()>
T["create"] = create_cases

local create_note = function(title, tags, path) child.lua(string.format([[require("notes.note").create(%q, %s, %q)]], title, tags and string.format("%q", tags) or "nil", path)) end

local get_files = function(dir) return utils.glob_md(child, dir) end

---@type {name: string, title: string, tags?: string, check: fun(files: string[], content: string[], dir: string)}[]
local cases = {
  {
    name = "creates file with title and tags",
    title = "Hello",
    tags = "tag1, tag2",
    check = function(_, content)
      eq(content[1], "# Hello")
      eq(content[3], "**Tags:** #tag1, #tag2")
    end,
  },
  {
    name = "handles nil tags",
    title = "No Tags",
    tags = nil,
    check = function(_, content)
      eq(content[1], "# No Tags")
      eq(#content, 2)
    end,
  },
  {
    name = "handles empty string tags",
    title = "Empty Tags",
    tags = "",
    check = function(_, content)
      eq(content[1], "# Empty Tags")
      eq(#content, 2)
    end,
  },
  {
    name = "empty title becomes untitled",
    title = "",
    tags = nil,
    check = function(files, content)
      eq(content[1], "# untitled")
      local filename = vim.fs.basename(files[1])

      eq(filename:match(p.date_prefix .. p.id_suffix .. "%-untitled" .. p.md_end) ~= nil, true)
    end,
  },
  {
    name = "filename format is correct",
    title = "Test Title",
    tags = nil,
    check = function(files)
      local filename = vim.fs.basename(files[1])

      eq(filename:match(p.date_prefix .. p.id_suffix .. "%-test%-title" .. p.md_end) ~= nil, true)
    end,
  },
}

vim.iter(cases):each(
  ---@param case {name: string, title: string, tags?: string, check: fun(files: string[], content: string[], dir: string)}
  function(case)
    create_cases[case.name] = function()
      local temp_dir = utils.temp_dir()
      utils.setup(child, temp_dir)
      create_note(case.title, case.tags, temp_dir)

      local files = get_files(temp_dir)

      eq(#files, 1)
      utils.assert_file_exists(child, files[1])

      local content = utils.read_file(child, files[1])
      case.check(files, content, temp_dir)
    end
  end
)

T["create"]["returns a directory error and reports it once"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir)
  ---@type {path: string|userdata, err: string|userdata, messages: string[], content: string[]}
  local result = child.lua(string.format(
    [[
      local file = %q .. "/parent"
      vim.fn.writefile({ "keep" }, file)
      local messages = {}
      vim.notify = function(message) table.insert(messages, message) end
      local path, err = require("notes.note").create("Title", nil, file .. "/child")
      return { path = path or vim.NIL, err = err or vim.NIL, messages = messages, content = vim.fn.readfile(file) }
    ]],
    temp_dir
  ))

  assert(type(result) == "table")
  eq(result.path, vim.NIL)
  eq(type(result.err), "string")
  eq(#result.messages, 1)
  eq(result.content, { "keep" })
end

T["create"]["uses an untitled filename when the title has no ASCII characters"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir)
  create_note("日本語", nil, temp_dir)

  local files = get_files(temp_dir)

  eq(#files, 1)
  eq(vim.fs.basename(files[1]):match("%-untitled%.md$") ~= nil, true)
  eq(utils.read_file(child, files[1])[1], "# 日本語")
end

T["create"]["retries an ID collision without overwriting the note"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir)
  local existing = vim.fs.joinpath(temp_dir, "20250101AAAA-title.md")
  child.lua(string.format(
    [[
      vim.fn.writefile({ "# Existing" }, %q)
      local ids = { "20250101AAAA", "20250101BBBB" }
      require("notes.utils").generate_file_id = function() return table.remove(ids, 1) end
      require("notes.note").create("Title", nil, %q)
    ]],
    existing,
    temp_dir
  ))

  eq(utils.read_file(child, existing), { "# Existing" })
  eq(utils.read_file(child, vim.fs.joinpath(temp_dir, "20250101BBBB-title.md"))[1], "# Title")
end

T["create"]["removes an incomplete note and does not retry a write error"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir)
  ---@type {path: string|nil, err: string|nil, calls: integer, files: string[]}
  local result = child.lua(string.format(
    [[
      local calls = 0
      require("notes.utils").generate_file_id = function()
        calls = calls + 1
        return "20250101AAAA"
      end
      local original = vim.uv.fs_write
      vim.uv.fs_write = function() return nil, "simulated write failure", "EIO" end
      vim.notify = function() end
      local path, err = require("notes.note").create("Title", nil, %q)
      vim.uv.fs_write = original
      return { path = path, err = err, calls = calls, files = vim.fn.glob(%q, 0, 1) }
    ]],
    temp_dir,
    vim.fs.joinpath(temp_dir, "*.md")
  ))

  assert(type(result) == "table")
  eq(result.path, nil)
  eq(result.err, "EIO")
  eq(result.calls, 1)
  eq(result.files, {})
end

T["create"]["creates parent directories for custom path"] = function()
  local temp_dir = utils.temp_dir()
  local sub_dir = vim.fs.joinpath(temp_dir, "sub", "deep")

  utils.setup(child, temp_dir)
  create_note("Deep Note", nil, sub_dir)

  local files = get_files(sub_dir)

  eq(#files, 1)
  utils.assert_file_exists(child, files[1])

  local content = utils.read_file(child, files[1])

  eq(content[1], "# Deep Note")
end

return T
