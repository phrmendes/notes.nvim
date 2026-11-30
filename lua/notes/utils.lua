---
--- Pure utility functions for notes.nvim
---

---@private
local utils = {}

--- Normalizes a word by converting it to lowercase, then replacing accented
--- characters with their unaccented equivalents, and replacing spaces and non-word characters with hyphens.
---@param input string The input to normalize.
---@return string normalized_string The normalized input.
utils.normalize = function(input)
  -- `vim.fn.tolower` folds Unicode, so "Água" becomes "água" before the map.
  local normalized_input = vim.fn.tolower(input)

  local replacements = {
    ["á"] = "a",
    ["à"] = "a",
    ["â"] = "a",
    ["ã"] = "a",
    ["ä"] = "a",
    ["å"] = "a",
    ["é"] = "e",
    ["è"] = "e",
    ["ê"] = "e",
    ["ë"] = "e",
    ["í"] = "i",
    ["ì"] = "i",
    ["î"] = "i",
    ["ï"] = "i",
    ["ó"] = "o",
    ["ò"] = "o",
    ["ô"] = "o",
    ["õ"] = "o",
    ["ö"] = "o",
    ["ø"] = "o",
    ["ú"] = "u",
    ["ù"] = "u",
    ["û"] = "u",
    ["ü"] = "u",
    ["ý"] = "y",
    ["ÿ"] = "y",
    ["ñ"] = "n",
    ["ç"] = "c",
    ["ß"] = "ss",
  }

  vim.iter(replacements):each(function(accented, plain) normalized_input = normalized_input:gsub(accented, plain) end)

  normalized_input = normalized_input:gsub("[^%w%s]", ""):gsub("%s+", "-")

  return normalized_input
end

--- Creates a string of tags from a string.
---@param str string The string to split.
---@param sep string The separator to use for splitting the string.
---@return string tags A string with tags separated by commas and prefixed with #.
utils.create_tags = function(str, sep)
  local tags = vim.iter(string.gmatch(str, "([^" .. sep .. "]+)")):map(function(i) return "#" .. i:gsub("^%s*(.-)%s*$", "%1") end):totable()

  return table.concat(tags, ", ")
end

--- Generates a random string of characters or numbers.
---@param n number The length of the string.
---@param char? boolean If true, generates random uppercase letters; otherwise, generates random numbers.
---@return string random_str A string of random characters or numbers.
utils.generate_id = function(n, char)
  local base = char and 65 or 48
  local offset = char and 25 or 9
  local chars = {}

  for i = 1, n do
    chars[i] = string.char(math.random(base, base + offset))
  end

  return table.concat(chars)
end

--- Generates a file ID with date prefix.
---@return string file_id A string in format YYYYMMDDXXXX (date + 4 random uppercase letters)
utils.generate_file_id = function() return os.date("%Y%m%d") .. utils.generate_id(4, true) end

--- Parse a YYYY-MM-DD date string into a time value
---@param date_string string Date in YYYY-MM-DD format.
---@return integer|nil time The date as os.time(), or nil if invalid
utils.parse_date = function(date_string)
  local year, month, day = date_string:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")

  if not year then return nil end

  local y, m, d = tonumber(year), tonumber(month), tonumber(day)

  if not y or not m or not d then return nil end

  local time = os.time({ year = y, month = m, day = d })

  if not time then return nil end

  local t = os.date("*t", time)

  if t.year ~= y or t.month ~= m or t.day ~= d then return nil end

  return time
end

--- Write content to disk and open the file
---@param full_path string Path to the Markdown file.
---@param lines string[] Content lines
---@param label string Human-readable label for error messages
---@param mode? string File open mode (default "w")
---@return string | nil full_path Created path, or nil if the write fails.
---@return string | nil error Write or open error, or nil on success.
utils.write_markdown_file = function(full_path, lines, label, mode)
  local content = table.concat(lines, "\n") .. "\n"
  local fd, err, open_code = vim.uv.fs_open(full_path, mode or "w", 420)

  if not fd then
    if mode == "wx" and open_code == "EEXIST" then return nil, open_code end

    vim.notify("Failed to create " .. label .. ": " .. tostring(err), vim.log.levels.ERROR)
    return nil, open_code or tostring(err)
  end

  local written, _, write_code = vim.uv.fs_write(fd, content)
  local closed, _, close_code = vim.uv.fs_close(fd)

  if written ~= #content or not closed then
    if mode == "wx" then vim.uv.fs_unlink(full_path) end
    vim.notify("Failed to write " .. label .. ": incomplete write", vim.log.levels.ERROR)
    return nil, write_code or close_code or "EIO"
  end

  err = utils.edit(full_path)
  if err ~= nil then return full_path, err end

  return full_path
end

--- Create directory and parents if they don't exist
---@param path string Directory path to create.
---@return boolean created Whether a directory was created.
---@return string|nil error Directory creation error, or nil on success.
utils.mkdirp = function(path)
  local stat = vim.uv.fs_stat(path)
  if stat and stat.type == "directory" then return false end

  local ok, result = pcall(vim.fn.mkdir, path, "p")
  if not ok or result ~= 1 then
    local err = "Failed to create directory " .. path .. ": " .. tostring(result)
    vim.notify(err, vim.log.levels.ERROR)
    return false, err
  end

  return true
end

--- Open a file in the current buffer
---
--- Handles two common cases that would otherwise prompt the user:
---
--- 1. A stale `.swp` file from a previous Neovim session (E13: "File
---    exists and is not a new version"). This happens when the file
---    was modified externally between sessions — the plugin writes
---    files via `fs_open` after the user has typed the title, which
---    makes any swap file from a prior crash definitively stale.
---
--- 2. The file is already loaded in another buffer (W13: "File has
---    changed since editing started"). In that case we switch to the
---    existing buffer and trigger a reload check.
---
---@param path string|nil File path to open, or nil to do nothing.
---@param lnum number|nil Line number to position the cursor at
---@return string|nil error Open error, or nil on success.
utils.edit = function(path, lnum)
  if not path then return end

  local bufnr = vim.fn.bufnr(path)
  local ok, err
  if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
    ok, err = pcall(vim.api.nvim_set_current_buf, bufnr)
    if ok then pcall(function() vim.cmd("checktime") end) end
  else
    -- `nvim_cmd` takes the path literally, so `%`, `#`, and wildcards stay safe.
    ok, err = pcall(vim.api.nvim_cmd, {
      cmd = "edit",
      args = { path },
      mods = { silent = true },
      magic = { file = false, bar = false },
    }, {})
  end

  if not ok then
    vim.notify("Failed to open " .. path .. ": " .. tostring(err), vim.log.levels.ERROR)
    return tostring(err)
  end

  if lnum then pcall(vim.api.nvim_win_set_cursor, 0, { lnum, 0 }) end
end

--- Convert a value to a string.
---@param item any Value to convert.
---@return string text String representation of the value.
utils.coerce_to_string = function(item)
  if type(item) == "string" then return item end

  return tostring(item)
end

return utils
