---
--- Note creation module for notes.nvim
---

local config = require("notes.config")
local utils = require("notes.utils")

---@private
local note = {}

--- Create a new note
---@param title string The title of the note
---@param tags string | nil Comma-separated tags (optional)
---@param path string | nil Custom path for the note (optional)
---@return string | nil note_path Created note path, or nil if creation fails.
---@return string | nil error Creation or open error, or nil on success.
function note.create(title, tags, path)
  title = (not title or title == "") and "untitled" or title

  path = path or config.path

  if not path then
    local err = "Notes not configured: run setup() first"
    vim.notify(err, vim.log.levels.ERROR)
    return nil, err
  end

  local _, err = utils.mkdirp(path)
  if err ~= nil then return nil, err end

  local slug = utils.normalize(title)
  if slug == "" then slug = "untitled" end

  local lines = { "# " .. title, "" }

  if tags and tags ~= "" then
    local tags_line = "**Tags:** " .. utils.create_tags(tags, ",")
    vim.list_extend(lines, { tags_line, "" })
  end

  for _ = 1, 5 do
    local filename = utils.generate_file_id() .. "-" .. slug .. ".md"
    local full_path = vim.fs.joinpath(path, filename)
    local written
    written, err = utils.write_markdown_file(full_path, lines, "note", "wx")

    if err ~= nil and err ~= "EEXIST" then return written, err end
    if written then return written end
  end

  err = "Failed to create note: no unused file name"
  vim.notify(err, vim.log.levels.ERROR)
  return nil, err
end

return note
