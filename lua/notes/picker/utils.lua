--- Picker-specific utilities

local coerce_to_string = require("notes.utils").coerce_to_string
local edit = require("notes.utils").edit

---@private
local utils = {}

--- Collect all .md files recursively from a directory
---@param dir string Directory to search.
---@return string[] files Sorted paths relative to the search directory.
utils.list_md_files = function(dir)
  local files = vim.fs.dir(dir, { depth = math.huge })
  local items = vim.iter(files):filter(function(file, kind) return kind == "file" and vim.endswith(file, ".md") end):map(function(file, _) return file end):totable()
  table.sort(items)
  return items
end

--- Run ripgrep and deliver parsed lines.
---@param dir string Directory to search.
---@param glob string File pattern to search.
---@param pattern string|nil Literal search text, or nil to cancel.
---@param callback fun(matches: NotesGrepMatch[]) Receives the parsed matches.
utils.rg = function(dir, glob, pattern, callback)
  if not pattern or pattern == "" then return end

  local command = { "rg", "-n", "--with-filename", "--null", "--no-heading", "-F", "--color=never", "--glob", glob, "--", pattern, dir }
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

      local items = vim
        .iter(vim.split(obj.stdout or "", "\n", { trimempty = true }))
        :map(function(line)
          local path, lnum, text = line:match("^(.-)%z(%d+):(.*)$")
          if path then return { path = path, lnum = tonumber(lnum), text = text } end
        end)
        :totable()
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
    if choice.path and choice.lnum and choice.lnum > 0 then edit(choice.path, choice.lnum) end
    return
  end

  choice = coerce_to_string(choice)
  if vim.uv.fs_stat(choice) then
    edit(choice)
    return
  end

  local path, lnum_text = choice:match("^(.-):(%d+):")
  local lnum = tonumber(lnum_text or "")

  if not path or not lnum then
    edit(choice)
    return
  end
  if lnum < 1 then return end

  edit(path, lnum)
end

return utils
