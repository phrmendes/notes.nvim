local test = require("mini.test")
local utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality

local child, T = utils.new_child_set()

T["setup_errors"] = new_set()

T["setup_errors"]["returns configuration errors without throwing"] = function()
  ---@type {ok: boolean, err: string|userdata}
  local result = child.lua([[
    local notes = require("notes")
    local merge = vim.tbl_deep_extend
    vim.tbl_deep_extend = function() error("configuration failed") end
    local ok, err = pcall(notes.setup, {})
    vim.tbl_deep_extend = merge
    return { ok = ok, err = err or vim.NIL }
  ]])

  eq(result.ok, true)
  local err = result.err
  eq(type(err), "string")
  assert(type(err) == "string")
  eq(err:find("configuration failed", 1, true) ~= nil, true)
end

T["setup_errors"]["returns a directory error and reports it once"] = function()
  local temp_dir = utils.temp_dir()
  ---@type {err: string|userdata, messages: string[], content: string[]}
  local result = child.lua(string.format(
    [[
      local parent = %q .. "/parent"
      vim.fn.writefile({ "keep" }, parent)
      local messages = {}
      vim.notify = function(message) table.insert(messages, message) end
      local err = require("notes").setup({ path = parent .. "/child", lsp = false })
      return { err = err or vim.NIL, messages = messages, content = vim.fn.readfile(parent) }
    ]],
    temp_dir
  ))

  eq(type(result.err), "string")
  eq(#result.messages, 1)
  eq(result.content, { "keep" })
end

local journal_cases = new_set() ---@type table<string, fun()>
T["journal"] = journal_cases

local open_journal = function(date, tags, title_format, temp_dir)
  local date_arg = date and string.format("%q", date) or "nil"
  local tags_arg = tags and string.format("%q", tags) or "nil"

  child.lua(string.format(
    [[
      require("notes.config").setup({ path = %q%s })
      require("notes").journal(%s, %s)
    ]],
    temp_dir or "",
    title_format and string.format([[, journal = { title_format = %q }]], title_format) or "",
    date_arg,
    tags_arg
  ))
end

---@type {name: string, date?: string, tags?: string, title_format?: string, expected_filename: string, expected_heading: string, expected_tags: string}[]
local cases = {
  {
    name = "creates today's entry with #journal tag",
    date = nil,
    tags = nil,
    expected_filename = os.date("%Y%m%d") .. ".md",
    expected_heading = "# " .. os.date("%Y-%m-%d"),
    expected_tags = "**Tags:** #journal",
  },
  {
    name = "opens specific date",
    date = "2026-01-15",
    tags = nil,
    expected_filename = "20260115.md",
    expected_heading = "# 2026-01-15",
    expected_tags = "**Tags:** #journal",
  },
  {
    name = "appends user tags to #journal",
    date = nil,
    tags = "work, daily",
    expected_filename = os.date("%Y%m%d") .. ".md",
    expected_heading = "# " .. os.date("%Y-%m-%d"),
    expected_tags = "**Tags:** #journal, #work, #daily",
  },
  {
    name = "respects custom title format",
    date = nil,
    tags = nil,
    title_format = "%Y/%m/%d",
    expected_filename = os.date("%Y%m%d") .. ".md",
    expected_heading = "# " .. os.date("%Y/%m/%d"),
    expected_tags = "**Tags:** #journal",
  },
}

vim.iter(cases):each(
  ---@param case {name: string, date?: string, tags?: string, title_format?: string, expected_filename: string, expected_heading: string, expected_tags: string}
  function(case)
    journal_cases[case.name] = function()
      local temp_dir = utils.temp_dir()

      utils.setup(child, temp_dir)
      open_journal(case.date, case.tags, case.title_format, temp_dir)

      local journal_dir = utils.journal_glob(child, temp_dir)

      eq(#journal_dir, 1)

      local filename = vim.fs.basename(journal_dir[1])

      eq(filename, case.expected_filename)

      local content = utils.read_file(child, journal_dir[1])

      eq(content[1], case.expected_heading)
      eq(content[3], case.expected_tags)
    end
  end
)

T["journal"]["opens existing entry without creating duplicate"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  open_journal(nil, nil, nil, temp_dir)
  open_journal(nil, nil, nil, temp_dir)

  local journal_dir = utils.journal_glob(child, temp_dir)

  eq(#journal_dir, 1)
end

T["journal"]["preserves an entry created by another process"] = function()
  local dir = utils.temp_dir()
  utils.setup(child, dir)
  ---@type {ok: boolean, path: string|nil, err: string|userdata, injected: boolean, contents: string[]}
  local result = child.lua(string.format(
    [[
      local path = vim.fs.joinpath(%q, "journal", "20260115.md")
      local original = vim.uv.fs_open
      local injected = false
      vim.uv.fs_open = function(name, ...)
        if name == path and not injected then
          injected = true
          vim.fn.writefile({ "# Concurrent entry", "important content" }, path)
        end
        return original(name, ...)
      end
      local ok, result, err = pcall(require("notes").journal, "2026-01-15")
      vim.uv.fs_open = original
      return { ok = ok, path = result, err = err or vim.NIL, injected = injected, contents = vim.fn.readfile(path) }
    ]],
    dir
  ))

  eq(result.ok, true)
  eq(result.injected, true)
  eq(result.path, vim.fs.joinpath(dir, "journal", "20260115.md"))
  eq(result.err, vim.NIL)
  eq(result.contents, { "# Concurrent entry", "important content" })
end

T["journal"]["shows error for invalid date format"] = function()
  local temp_dir = utils.temp_dir()

  utils.setup(child, temp_dir)
  utils.mock.notify(child)
  open_journal("not-a-date", nil, nil, temp_dir)

  local notified = utils.mock.notify_message(child)

  eq(notified ~= nil, true)
end

T["journal"]["returns and reports an invalid date once"] = function()
  local temp_dir = utils.temp_dir()
  utils.setup(child, temp_dir)
  ---@type {path: string|userdata, err: string|userdata, messages: string[]}
  local result = child.lua([[
    local messages = {}
    vim.notify = function(message) table.insert(messages, message) end
    local path, err = require("notes").journal("not-a-date")
    return { path = path or vim.NIL, err = err or vim.NIL, messages = messages }
  ]])

  eq(result.path, vim.NIL)
  eq(result.err, "Invalid date: not-a-date (expected YYYY-MM-DD)")
  eq(result.messages, { result.err })
end

T["journal"]["shows error when setup not called"] = function()
  utils.mock.notify(child)
  child.lua([[require("notes").journal()]])

  local notified = utils.mock.notify_message(child)

  eq(notified ~= nil, true)
end

T["journal"]["supports brazilian portuguese locale"] = function()
  local temp_dir = utils.temp_dir()

  child.lua([[
    _G.locale_pt = os.setlocale("pt_BR.UTF-8") ~= nil
  ]])

  if not child.lua_get("_G.locale_pt") then return end

  open_journal("2026-04-13", nil, "%d de %B de %Y", temp_dir)

  local journal_dir = utils.journal_glob(child, temp_dir)

  eq(#journal_dir, 1)

  local content = utils.read_file(child, journal_dir[1])

  eq(content[1], "# 13 de abril de 2026")
end

return T
