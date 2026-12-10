--- A simple note taking plugin for neovim.

local config = {}
local utils = require("notes.utils")

---@type NotesResolvedConfig
local defaults = {
  path = vim.env.HOME .. "/Documents/notes",
  picker = "native",
  lsp = { marksman = { enabled = true }, ltex_plus = { enabled = true, language = "en-US", languages = {} } },
  journal = { title_format = "%Y-%m-%d" },
}

---@type string|nil
config.path = nil

---@type PickerBackend?
config.picker = nil

---@type string[]
config.ltex_languages = {}

---@type NotesJournalConfig
config.journal = {}

---@param opts NotesLtexPlusConfig
---@param read_ltex_data fun(): NotesLtexData
---@return NotesResolvedLtexPlusConfig
local function ltex_settings(opts, read_ltex_data)
  local settings = vim.tbl_extend("force", {}, opts) ---@type NotesResolvedLtexPlusConfig
  settings.enabled = nil

  local languages = settings.languages or {}
  local language = languages.default or settings.language or "en-US"
  settings.language = language

  local picker_list = { language }
  local additionals = vim.iter(languages.additionals or {}):filter(function(additional) return additional ~= language end):totable()

  vim.list_extend(picker_list, additionals)

  config.ltex_languages = picker_list
  settings.languages = nil
  settings.notes_languages = picker_list

  local persisted = read_ltex_data()

  settings.dictionary = persisted.dictionary
  settings.disabledRules = persisted.disabledRules
  settings.hiddenFalsePositives = persisted.hiddenFalsePositives

  return settings
end

---@param lsp notes.lsp
local function register_ltex_filetypes(lsp)
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("NotesLsp", { clear = false }),
    pattern = { "markdown", "tex" },
    callback = function(args) lsp.start(args.buf) end,
  })
end

---@type table<string, fun(opts: boolean|NotesLtexPlusConfig|nil)>
local servers = {
  marksman = function(opts)
    if not opts or (opts ~= true and opts.enabled == false) then return end

    vim.lsp.enable("marksman")
  end,
  ltex_plus = function(opts)
    if not opts or (opts ~= true and opts.enabled == false) then return end

    local lsp = require("notes.lsp")
    local read_ltex_data = require("notes.lsp.utils").read_ltex_data

    register_ltex_filetypes(lsp)

    if type(opts) ~= "table" then
      vim.lsp.config("ltex_plus", {})
      return
    end

    vim.lsp.config("ltex_plus", { settings = { ltex = ltex_settings(opts, read_ltex_data) } })
  end,
}

--- Setup configuration
---@param opts UserConfig | nil User configuration options
---@return string|nil error Setup error, or nil on success.
function config.setup(opts)
  opts = opts or {}

  local ok, merged = pcall(vim.tbl_deep_extend, "force", defaults, opts)
  if not ok then return tostring(merged) end

  local created, err = utils.mkdirp(merged.path)
  if err ~= nil then return err end
  if created then vim.notify("Created notes directory at: " .. merged.path, vim.log.levels.INFO) end

  local journal_path = merged.journal.path or vim.fs.joinpath(merged.path, "journal")
  created, err = utils.mkdirp(journal_path)
  if err ~= nil then return err end

  err = config.set_picker(merged.picker)
  if err ~= nil then return err end

  config.path = merged.path
  config.journal.path = journal_path
  config.journal.title_format = merged.journal.title_format

  local group_err
  ok, group_err = pcall(vim.api.nvim_create_augroup, "NotesLsp", { clear = true })
  if not ok then return tostring(group_err) end
  if not merged.lsp then return end

  local failure = nil ---@type string|nil
  ---@param name string
  ---@param setup fun(opts: boolean|NotesLtexPlusConfig|nil)
  local function start(name, setup)
    if failure ~= nil then return end

    local succeeded, server_err = pcall(setup, merged.lsp[name])
    if not succeeded then failure = tostring(server_err) end
  end
  vim.iter(servers):each(start)

  return failure
end

--- Swap the active picker at runtime
---@param name string|PickerBackend Backend name or custom backend.
---@return string|nil error Picker load error, or nil on success.
function config.set_picker(name)
  if type(name) == "table" then
    config.picker = name
    return
  end

  local ok, picker = pcall(require, "notes.picker")
  if not ok then return tostring(picker) end

  config.picker = picker[name]
end

return config
