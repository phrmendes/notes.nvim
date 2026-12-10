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
  local win = vim.api.nvim_get_current_win()

  get_picker().files(items, dir, function(choice)
    if not choice or not vim.api.nvim_win_is_valid(win) then return end
    local path = vim.fs.joinpath(dir, choice)
    vim.api.nvim_win_call(win, function() on_choice(path) end)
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
  local win = vim.api.nvim_get_current_win()

  get_picker().grep(dir, glob, function(choice)
    if not choice or not vim.api.nvim_win_is_valid(win) then return end
    vim.api.nvim_win_call(win, function() on_choice(choice) end)
  end)
end

return picker
