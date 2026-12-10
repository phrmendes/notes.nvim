--- Native picker backend — uses vim.ui.select / vim.ui.input

local rg = require("notes.picker.utils").rg

local native = {}

--- Select a note with the native picker.
---@param items string[] Relative note paths to select.
---@param _ string|nil Unused note directory.
---@param on_choice fun(choice: string|nil) Receives the selected path, or nil on cancellation.
native.files = function(items, _, on_choice)
  local win = vim.api.nvim_get_current_win()

  vim.async
    .run(
      ---@return nil
      function()
        vim.async.sleep(0)
        if not vim.api.nvim_win_is_valid(win) then return nil end

        local choice = nil ---@type string|nil
        vim.async.await(
          ---@param done fun(success: boolean)
          function(done)
            vim.api.nvim_win_call(win, function()
              vim.ui.select(items, { prompt = "Notes" }, function(value)
                choice = value
                done(true)
              end)
            end)
          end
        )
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(choice) end) end
        return nil
      end
    )
    :raise_on_error()
end

--- Search note text with the native picker.
---@param dir string Directory to search.
---@param glob string File pattern to search.
---@param on_choice fun(choice: NotesGrepMatch|nil) Receives the selected match, or nil.
native.grep = function(dir, glob, on_choice)
  local win = vim.api.nvim_get_current_win()

  vim.async
    .run(
      ---@return nil
      function()
        vim.async.sleep(0)
        if not vim.api.nvim_win_is_valid(win) then return nil end

        local pattern = nil ---@type string|nil
        vim.async.await(
          ---@param done fun(success: boolean)
          function(done)
            vim.api.nvim_win_call(win, function()
              vim.ui.input({ prompt = "Grep pattern: " }, function(value)
                pattern = value
                done(true)
              end)
            end)
          end
        )
        if not pattern or pattern == "" or not vim.api.nvim_win_is_valid(win) then return nil end

        local items = nil ---@type NotesGrepMatch[]|nil
        vim.async.await(
          ---@param done fun(success: boolean)
          function(done)
            rg(dir, glob, pattern, function(matches)
              items = matches
              done(true)
            end)
          end
        )
        if not items or not vim.api.nvim_win_is_valid(win) then return nil end

        local choice = nil ---@type NotesGrepMatch|nil
        vim.async.await(
          ---@param done fun(success: boolean)
          function(done)
            vim.api.nvim_win_call(win, function()
              vim.ui.select(items, {
                prompt = "Grep results",
                format_item = function(item) return string.format("%s:%d:%s", item.path, item.lnum, item.text) end,
              }, function(value)
                choice = value
                done(true)
              end)
            end)
          end
        )
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, function() on_choice(choice) end) end
        return nil
      end
    )
    :raise_on_error()
end

return native
