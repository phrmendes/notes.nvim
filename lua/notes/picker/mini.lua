--- Mini.pick backend

local mini = {}
local grep_choice = require("notes.picker.utils").grep_choice

--- Select a note with mini.pick.
---@param items string[] Relative note paths to select.
---@param dir string Directory that contains the notes.
---@param on_choice fun(choice: string|nil) Receives the selected path, or nil on cancellation.
mini.files = function(items, dir, on_choice)
  local ok, pick = pcall(require, "mini.pick")

  if not ok then
    vim.notify("mini.pick not available", vim.log.levels.ERROR)
    return
  end

  local win = vim.api.nvim_get_current_win()

  pick.start({
    source = {
      items = items,
      name = "Notes",
      cwd = dir,
      choose = function(item)
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(item) end) end
      end,
      show = function(buf_id, items_list, query) pick.default_show(buf_id, items_list, query, { show_icons = true }) end,
    },
  })
end

--- Search note text with mini.pick.
---@param dir string Directory to search.
---@param glob string File pattern to search.
---@param on_choice fun(choice: NotesGrepMatch|string|nil) Receives the selected match, text, or nil.
mini.grep = function(dir, glob, on_choice)
  local ok, pick = pcall(require, "mini.pick")

  if not ok then
    vim.notify("mini.pick not available", vim.log.levels.ERROR)
    return
  end

  local win = vim.api.nvim_get_current_win()

  pick.builtin.grep_live({ tool = "rg", globs = { glob, "!**/.*" } }, {
    source = {
      name = "Search in notes",
      cwd = dir,
      ---@param item string
      choose = function(item)
        local choice = grep_choice(item, dir)

        if choice and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(choice) end) end
      end,
      show = function(buf_id, items_list, query) pick.default_show(buf_id, items_list, query, { show_icons = true }) end,
    },
  })
end

return mini
