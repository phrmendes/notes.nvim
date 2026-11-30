---
--- Journal module for notes.nvim
---

local config = require("notes.config")
local utils = require("notes.utils")

---@private
local journal = {}

--- Resolve a date string to a time value
---@param date string | nil Date in YYYY-MM-DD format, or nil for today.
---@return integer | nil time Unix time, or nil if the date is invalid.
---@return string | nil error_message Error message, or nil on success.
---@private
local function resolve_time(date)
  if not date then return os.time() end

  local time = utils.parse_date(date)

  if not time then return nil, "Invalid date: " .. date .. " (expected YYYY-MM-DD)" end

  return time
end

--- Build the title and full path for a journal entry
---@param time integer Unix time for the entry.
---@param journal_path string Journal directory.
---@return string title Formatted entry title.
---@return string full_path Full path to the entry.
---@private
local function build_path(time, journal_path)
  local fmt = config.journal.title_format or "%Y-%m-%d"
  local title = tostring(os.date(fmt, time))
  local filename = os.date("%Y%m%d", time) .. ".md"
  local path = vim.fs.joinpath(journal_path, filename)

  return title, path
end

--- Write journal entry content to disk
---@param path string Path for the journal entry.
---@param title string Entry heading.
---@param tags string | nil Comma-separated tags, or nil.
---@return string | nil full_path Journal path, or nil on failure.
---@return string | nil error Write error, or nil on success.
---@private
local function write_entry(path, title, tags)
  local lines = { "# " .. title, "" }
  local all_tags = "#journal"

  if tags and tags ~= "" then all_tags = all_tags .. ", " .. utils.create_tags(tags, ",") end

  table.insert(lines, "**Tags:** " .. all_tags)
  table.insert(lines, "")

  return utils.write_markdown_file(path, lines, "journal entry", "wx")
end

--- Open or create a journal entry for the given date
---@param date string | nil Date in YYYY-MM-DD format (defaults to today)
---@param tags string | nil Comma-separated user tags
---@return string | nil path Journal entry path, or nil if unavailable.
---@return string | nil error Creation or open error, or nil on success.
function journal.open(date, tags)
  local journal_path = config.journal.path

  if not journal_path then
    local err = "Journal not configured: run setup() first"
    vim.notify(err, vim.log.levels.ERROR)
    return nil, err
  end

  local time, err = resolve_time(date)

  if not time then
    err = err or "Invalid journal date"
    vim.notify(err, vim.log.levels.ERROR)
    return nil, err
  end

  local title, path = build_path(time, journal_path)

  if vim.uv.fs_stat(path) then
    err = utils.edit(path)
    return path, err
  end

  local written
  written, err = write_entry(path, title, tags)
  if err == "EEXIST" then return path, utils.edit(path) end
  return written, err
end

return journal
