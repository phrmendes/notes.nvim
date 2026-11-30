--- Picker-specific utilities

local edit = require("notes.utils").edit

---@private
local utils = {}

--- Collect all .md files recursively from a directory
---@param dir string Directory to search.
---@return string[] files Sorted paths relative to the search directory.
utils.list_md_files = function(dir)
  local base = vim.fs.normalize(vim.fs.abspath(dir))
  local files = vim.fs.dir(base, {
    depth = 2147483647,
    skip = function(path) return not vim.startswith(vim.fs.basename(path), ".") end,
  })
  local items = vim
    .iter(files)
    :filter(function(path, kind) return kind == "file" and not vim.startswith(vim.fs.basename(path), ".") and vim.endswith(path, ".md") end)
    :map(function(path) return path end)
    :totable()
  table.sort(items)

  return items
end

--- Convert a line number to an integer when it is safe to use.
---@param value string|number|nil Line number to validate.
---@return integer|nil line Valid line number, or nil.
function utils.line_number(value)
  local number = type(value) == "number" and value or tonumber(value)

  if not number or number < 1 or number > 9007199254740991 or number % 1 ~= 0 then return end

  return math.floor(number)
end

---@param item string
---@param dir string
---@return NotesGrepMatch|string|nil
function utils.grep_choice(item, dir)
  local path, lnum = item:match("^(.-)%z(%d+)%z")

  if not path then return item end

  local number = utils.line_number(lnum)
  if number then return { path = vim.fs.joinpath(dir, path), lnum = number } end
end

---@param output string
---@return NotesGrepMatch[]
local function parse_matches(output)
  return vim
    .iter(vim.gsplit(output, "\n", { plain = true, trimempty = true }))
    :map(function(line)
      local path, lnum, text = line:match("^(.-)%z(%d+):(.*)$") ---@type string|nil, string|nil, string|nil
      local number = utils.line_number(lnum)

      if path and number and text then return { path = path, lnum = number, text = text } end
    end)
    :totable()
end

--- Run ripgrep and deliver parsed lines.
---@param dir string Directory to search.
---@param glob string File pattern to search.
---@param pattern string|nil Literal search text, or nil to cancel.
---@param callback fun(matches: NotesGrepMatch[]) Receives the parsed matches.
utils.rg = function(dir, glob, pattern, callback)
  if not pattern or pattern == "" then return end

  local command = { "rg", "-n", "--with-filename", "--null", "--no-heading", "-F", "--color=never", "--glob", glob, "--glob", "!**/.*", "--", pattern, dir }
  local ok, err = pcall(
    vim.system,
    command,
    { text = true },
    vim.schedule_wrap(function(obj)
      if obj.code == 1 then
        vim.notify("No matches found", vim.log.levels.INFO)
        return
      end

      if obj.code ~= 0 then
        vim.notify("Grep failed: exit code " .. obj.code, vim.log.levels.ERROR)
        return
      end

      local items = parse_matches(obj.stdout or "")
      if #items == 0 then
        vim.notify("No matches found", vim.log.levels.INFO)
        return
      end

      callback(items)
    end)
  )

  if not ok then vim.notify("Grep failed: " .. tostring(err), vim.log.levels.ERROR) end
end

--- Resolve the active picker or fall back to native
---@return PickerBackend picker Configured picker, or the native fallback.
utils.get_picker = function() return require("notes.config").picker or require("notes.picker.native") end

--- Handle a grep match, legacy file:lnum: string, or bare path.
---@param choice NotesGrepMatch|string|nil Selected match or path, or nil on cancellation.
utils.on_choice = function(choice)
  if not choice then return end

  if type(choice) == "table" then
    local lnum = type(choice.lnum) == "number" and utils.line_number(choice.lnum) or nil
    if type(choice.path) == "string" and lnum then edit(choice.path, lnum) end

    return
  end

  choice = tostring(choice)
  if vim.uv.fs_stat(choice) then
    edit(choice)
    return
  end

  local path, lnum_text = choice:match("^(.-):(%d+):")
  if not path or not lnum_text then
    edit(choice)
    return
  end

  local lnum = utils.line_number(lnum_text)
  if lnum then edit(path, lnum) end
end

return utils
