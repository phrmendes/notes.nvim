--- Picker module for notes.nvim

local picker = {}

local list_md_files = require("notes.picker.utils").list_md_files
local get_picker = require("notes.picker.utils").get_picker
local on_choice = require("notes.picker.utils").on_choice

picker.native = require("notes.picker.native")
picker.mini = require("notes.picker.mini")

--- Search for notes (list .md files)
---@param dir string | nil Directory to search (defaults to config path)
function picker.files(dir)
  local config = require("notes.config")
  dir = dir or config.path

  if not dir then
    vim.notify("Notes not configured: run setup() first", vim.log.levels.ERROR)
    return
  end

  local items = list_md_files(dir)

  get_picker().files(items, dir, function(choice)
    if choice then choice = vim.fs.joinpath(dir, choice) end

    on_choice(choice)
  end)
end

--- Grep in notes
---@param dir string | nil Directory to search (defaults to config path)
function picker.grep(dir)
  local config = require("notes.config")
  dir = dir or config.path

  if not dir then
    vim.notify("Notes not configured: run setup() first", vim.log.levels.ERROR)
    return
  end

  local glob = "*.md"

  get_picker().grep(dir, glob, on_choice)
end

return picker
