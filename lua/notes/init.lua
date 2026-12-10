--- *notes.nvim*
---
--- notes.nvim creates Markdown notes and daily journal entries. It searches
--- files and text, and provides optional Marksman and LTeX integration.
---
--- Setup ~
--- *notes-setup*
---
--- Call setup once at startup:
--- >lua
---   local err = require('notes').setup({
---     path = vim.fs.joinpath(vim.env.HOME, 'Documents', 'notes'),
---     journal = { title_format = '%Y-%m-%d' },
---     lsp = {
---       marksman = { enabled = true },
---       ltex_plus = {
---         enabled = true,
---         languages = { default = 'en-US', additionals = { 'pt-BR' } },
---       },
---     },
---   })
---   if err then return end
--- <
--- Setup returns an error on failure.
--- All options are optional:
--- - `path`: notes directory. The default is `~/Documents/notes`.
--- - `picker`: `native`, `mini`, or a custom backend. The default is `native`.
--- - `journal.path`: journal directory. The default is `<path>/journal`.
--- - `journal.title_format`: `os.date` format. The default is `%Y-%m-%d`.
--- - `lsp.marksman.enabled`: enable Marksman on setup. The default is true.
--- - `lsp.ltex_plus.enabled`: configure LTeX on setup. The default is true.
--- - `lsp.ltex_plus.languages`: default language and additional picker
---   languages. The default language is `en-US`.
---
--- Set either server's `enabled` option to false, or set `lsp = false` to
--- skip both. Setup does not start LTeX. See |notes-lsp|.
---
--- Requirements ~
--- *notes-requirements*
---
--- Use Neovim 0.13 or newer. Text search uses `rg` from ripgrep.
--- The `mini` picker requires mini.pick. Marksman and ltex-ls-plus require
--- their respective executables on PATH.
---
--- Commands ~
--- *notes-commands*
---
--- - `:Notes new` prompts for a title and optional comma-separated tags.
--- - `:Notes search` selects a Markdown file by name.
--- - `:Notes grep` searches Markdown file contents.
--- - `:Notes journal [date] [tags]` opens a journal entry. Use a date in
---   `YYYY-MM-DD` format and comma-separated tags without spaces.
---
--- The corresponding Lua functions are |notes.new()|, |notes.search()|,
--- |notes.grep()|, and |notes.journal()|. The plugin sets no keymaps.
---
--- Notes and journals ~
--- *notes-files*
---
--- Notes use the name `YYYYMMDDXXXX-title.md`. `XXXX` is a random
--- four-letter ID and `title` is a normalized title. An empty title becomes
--- `untitled`. Cancel either prompt to create nothing.
---
--- Journal files use the name `YYYYMMDD.md` and include the `#journal` tag.
--- A journal command opens an existing entry or creates one for the date.
---
--- Pickers ~
--- *notes-pickers*
---
--- `native` uses `vim.ui.select` and prompts for a literal search string.
--- `mini` uses mini.pick and provides live grep. Both exclude hidden files.
--- Use `require('notes').set_picker('mini')` to select mini.pick.
--- Set `picker` or call `set_picker()` with a table for a custom backend.
--- The table needs `files(items, dir, on_choice)` and
--- `grep(dir, glob, on_choice)` functions. The files callback takes a path
--- relative to `dir`. The grep callback takes `{ path = ..., lnum = ... }`
--- with an absolute path. Call either callback with nil to cancel.
---
--- LSP integration ~
--- *notes-lsp*
---
--- Setup enables Marksman by default. It configures ltex-ls-plus without
--- starting it. Use the `Enable spellcheck` code action to attach LTeX to
--- a Markdown or TeX buffer. The `Disable spellcheck` action detaches only
--- that buffer. You can also enable LTeX with `vim.lsp.enable('ltex_plus')`.
---
--- When LTeX is attached, `Pick language` opens the language picker.
--- Dictionary entries, disabled rules, and hidden false positives use JSON
--- files in `stdpath('data')/ltex`.
---
--- Development ~
--- *notes-development*
---
--- Run `devenv test` to run the checks and tests. The LuaLS hook uses
--- `.luarc.json` and checks ordinary Lua files, including tests. LuaLS does
--- not check Lua inside child-process strings. Dynamic values and upstream
--- metadata also limit its coverage.
---
--- Troubleshooting ~
--- *notes-health*
---
--- Run `:checkhealth notes` to check the notes path, server executables,
--- and saved LTeX data.
---
--- Apache License 2.0 Copyright (c) 2024 Pedro Mendes
---
---@tag notes
---@tag :Notes

local config = require("notes.config")
local journal = require("notes.journal")
local note = require("notes.note")
local picker = require("notes.picker")

local notes = {}

local commands = {
  new = function() notes.new() end,
  search = function() notes.search() end,
  grep = function() notes.grep() end,
  journal = function(args) notes.journal(args[2], args[3]) end,
}

--- Configure notes.nvim. Call this before other public functions.
---
--- See |notes-setup| for options and defaults.
---@param opts? UserConfig Options that override the defaults.
---@return string|nil error Setup error, or nil on success.
function notes.setup(opts)
  if vim.fn.has("nvim-0.13") == 0 then return "Neovim 0.13 or newer is required" end
  return config.setup(opts)
end

--- Prompt for a title and tags, then create and open a note.
--- Cancel either prompt to create nothing. An empty title becomes `untitled`.
---@param path? string Notes directory. Defaults to the configured path.
function notes.new(path)
  vim.ui.input({ prompt = "Title: " }, function(title)
    if title == nil then return end

    vim.ui.input({ prompt = "Tags (comma-separated): " }, function(tags)
      if tags == nil then return end

      note.create(title, tags, path)
    end)
  end)
end

--- Open or create a journal entry. Each entry includes the `#journal` tag.
---@param date? string Date in YYYY-MM-DD format. Defaults to today.
---@param tags? string Comma-separated tags.
---@return string|nil path Journal entry path, or nil if unavailable.
---@return string|nil error Creation or open error, or nil on success.
function notes.journal(date, tags) return journal.open(date, tags) end

--- Select a Markdown file by name and open it.
---@param path? string Directory to search. Defaults to the configured path.
function notes.search(path) picker.files(path) end

--- Search note contents and open the selected match.
---@param path? string Directory to search. Defaults to the configured path.
function notes.grep(path) picker.grep(path) end

--- Open the LTeX language picker when its command is available.
function notes.ltex_pick_language()
  local bufnr = vim.api.nvim_get_current_buf()
  local client = vim.lsp.get_clients({ name = "ltex_plus", bufnr = bufnr })[1]

  if not client then
    vim.notify("ltex-ls-plus not attached to this buffer", vim.log.levels.WARN)
    return
  end

  client:exec_cmd({ title = "Pick language", command = "_ltex.pickLanguage" }, { bufnr = bufnr })
end

--- Select the picker for subsequent searches.
---@param name string|PickerBackend Picker name or custom backend.
---@return string|nil error Picker load error, or nil on success.
function notes.set_picker(name) return config.set_picker(name) end

vim.api.nvim_create_user_command("Notes", function(opts)
  local args = vim.split(opts.args, "%s+", { trimempty = true })
  local sub = args[1]
  local handler = commands[sub]

  if not handler then
    vim.notify("Unknown Notes command: " .. (sub or ""), vim.log.levels.ERROR)
    return
  end

  handler(args)
end, {
  nargs = "*",
  desc = "Notes commands: " .. table.concat(vim.tbl_keys(commands), ", "),
  complete = function() return vim.tbl_keys(commands) end,
})

return notes
