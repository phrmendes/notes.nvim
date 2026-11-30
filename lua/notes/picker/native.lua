--- Native picker backend — uses vim.ui.select / vim.ui.input

local rg = require("notes.picker.utils").rg

local native = {}

--- Select a note with the native picker.
---@param items string[] Relative note paths to select.
---@param _ string|nil Unused note directory.
---@param on_choice fun(choice: string|nil) Receives the selected path, or nil on cancellation.
native.files = function(items, _, on_choice)
  local win = vim.api.nvim_get_current_win()

  vim.ui.select(items, { prompt = "Notes" }, function(choice)
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(choice) end) end
  end)
end

--- Search note text with the native picker.
---@param dir string Directory to search.
---@param glob string File pattern to search.
---@param on_choice fun(choice: NotesGrepMatch|nil) Receives the selected match, or nil.
native.grep = function(dir, glob, on_choice)
  local win = vim.api.nvim_get_current_win()

  vim.ui.input({ prompt = "Grep pattern: " }, function(pattern)
    rg(dir, glob, pattern, function(items)
      if not vim.api.nvim_win_is_valid(win) then return end

      vim.ui.select(items, {
        prompt = "Grep results",
        format_item = function(item) return string.format("%s:%d:%s", item.path, item.lnum, item.text) end,
      }, function(choice)
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(choice) end) end
      end)
    end)
  end)
end

return native
