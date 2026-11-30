---@class LtexSettings
---@field language string Current language code
---@field languages string[] Server-side multi-language list (default: {}; not configured by this plugin)
---@field notes_languages? string[] Picker language list (populated by config.setup; stripped from didChangeConfiguration)
---@field dictionary table<string, string[]> Words per language
---@field disabledRules table<string, string[]> Disabled rule IDs per language
---@field hiddenFalsePositives table<string, string[]> Hidden false positives per language
---@field spellCheck boolean Whether to perform grammar checks
---@field markdown table Settings for markdown parsing

---@class LtexClientConfig: vim.lsp.ClientConfig
---@field settings { ltex: LtexSettings }

---@class LtexClient: vim.lsp.Client
---@field config LtexClientConfig

---@class LtexPersistSpec
---@field setting LtexCategory Settings key (e.g. "dictionary")
---@field arg_key string Command argument key (e.g. "words")
---@field msg string Notification message format (receives lang and joined items)

local ltex_data = require("notes.lsp.utils")
local marker = " [*]"

---@type table<string, LtexPersistSpec>
local specs = {
  ["_ltex.addToDictionary"] = { setting = "dictionary", arg_key = "words", msg = "ltex: added to dictionary (%s): %s" },
  ["_ltex.disableRules"] = { setting = "disabledRules", arg_key = "ruleIds", msg = "ltex: disabled rules (%s): %s" },
  ["_ltex.hideFalsePositives"] = { setting = "hiddenFalsePositives", arg_key = "falsePositives", msg = "ltex: hid false positives (%s): %s" },
}

--- Notify about saved items.
---@param msg string Message format with language and items.
---@param lang string Language code.
---@param items string[] Items to include in the message.
---@private
local function notify(msg, lang, items) vim.notify(string.format(msg, lang, table.concat(items, ", ")), vim.log.levels.INFO) end

--- Reload ltex settings after a change. Strips `languages` and `notes_languages` from
--- the payload so ltex never sees the picker list — preventing it from skipping the
--- document check when the current `language` is a member of `languages`.
---@param client LtexClient LTeX client to notify.
---@param settings LtexSettings Settings to send.
---@private
local function reload_settings(client, settings)
  local payload = vim.tbl_extend("force", {}, settings) ---@type NotesJsonObject
  payload.languages = nil
  payload.notes_languages = nil

  client:notify("workspace/didChangeConfiguration", { settings = payload })
end

--- Get the ltex settings from a client.
---@param client LtexClient LTeX client.
---@return LtexSettings|nil settings Client LTeX settings, or nil if invalid.
---@return string|nil error Settings error, or nil on success.
---@private
local function get_settings(client)
  local settings = client.config.settings and client.config.settings.ltex
  if type(settings) ~= "table" then return nil, "Invalid LTeX settings" end

  return settings
end

--- Set the current language and notify + reload.
---@param client LtexClient LTeX client to notify.
---@param settings LtexSettings Settings to update.
---@param lang string Language code to select.
---@private
local function set_language(client, settings, lang)
  settings.language = lang
  vim.notify("ltex: language set to " .. lang, vim.log.levels.INFO)
  reload_settings(client, settings)
end

--- Show the language picker over the configured language list.
--- Reads from `config.ltex_languages` (set by notes.config), then falls back to
--- `settings.notes_languages` or `settings.languages` for standalone use.
--- Does nothing (with a warning) when no languages are configured.
---@param client LtexClient LTeX client to notify.
---@param settings LtexSettings Settings to update.
---@param bufnr integer Buffer that requested the picker.
---@private
local function pick_language(client, settings, bufnr)
  local langs = settings.notes_languages or settings.languages or {}
  if type(package.loaded["notes.config"]) == "table" then
    local cfg = require("notes.config")
    if #cfg.ltex_languages > 0 then langs = cfg.ltex_languages end
  end

  if #langs == 0 then
    vim.notify("ltex: no languages configured for picker", vim.log.levels.WARN)
    return
  end

  local items = vim.iter(langs):map(function(lang) return lang == settings.language and lang .. marker or lang end):totable()

  ---@param choice string|nil
  local function on_choice(choice)
    if not choice then return end

    if not vim.api.nvim_buf_is_valid(bufnr) or not vim.lsp.buf_is_attached(bufnr, client.id) then
      vim.notify("ltex-ls-plus not attached to this buffer", vim.log.levels.WARN)
      return
    end

    local lang = choice:gsub(vim.pesc(marker) .. "$", "")
    set_language(client, settings, lang)
  end

  vim.ui.select(items, { prompt = "Language" }, on_choice)
end

--- Request a re-check of the document from ltex.
---@param client LtexClient LTeX client to request a check from.
---@param bufnr integer Buffer to check.
---@param command lsp.Command Command with optional document parameters.
---@private
local function check_document(client, bufnr, command)
  local params = command.arguments and command.arguments[1] or {}
  if type(params) ~= "table" then params = {} end

  rawset(params, "uri", rawget(params, "uri") or vim.uri_from_bufnr(bufnr))
  client:request("workspace/executeCommand", { command = "_ltex.checkDocument", arguments = { params } })
end

--- Append items to a persisted category and update the in-memory settings.
---@param category LtexCategory Settings key (e.g. "dictionary")
---@param lang string Language code
---@param items string[] Items to append to the persisted list
---@param settings LtexSettings Client settings to update after the write.
---@return string|nil error Read or write error, or nil on success.
---@private
local function persist(category, lang, items, settings)
  local data, err = ltex_data.read_ltex_category(category)
  if err ~= nil then return err end
  if not data then return "Could not read LTeX " .. category end

  local updated = vim.deepcopy(data)

  vim.iter(pairs(settings[category] or {})):each(function(language, values)
    if updated[language] == nil then updated[language] = vim.deepcopy(values) end
  end)

  local existing = updated[lang] or {}
  vim.list_extend(existing, items)
  updated[lang] = existing

  err = ltex_data.write_ltex_category(category, updated)
  if err ~= nil then return err end

  if category == "dictionary" then
    settings.dictionary = updated
  elseif category == "disabledRules" then
    settings.disabledRules = updated
  else
    settings.hiddenFalsePositives = updated
  end
end

---@param client LtexClient
---@param settings LtexSettings
---@param spec LtexPersistSpec
---@param command lsp.Command
local function apply_command(client, settings, spec, command)
  local entries = ltex_data.command_entries(command, spec.arg_key)
  if not entries then
    vim.notify("Invalid LTeX " .. spec.setting .. " command", vim.log.levels.ERROR)
    return
  end

  local changed = false

  vim.iter(entries):each(function(lang, items)
    local err = persist(spec.setting, lang, items, settings)
    if err ~= nil then
      vim.notify("Failed to save LTeX " .. spec.setting .. ": " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    changed = true
    notify(spec.msg, lang, items)
  end)

  if changed then reload_settings(client, settings) end
end

--- Build the full _ltex.* command handler table for a client.
---@param client LtexClient LTeX client that owns the commands.
---@return table<string, function>|nil commands Command names mapped to handlers, or nil on failure.
---@return string|nil error Settings error, or nil on success.
---@private
local function make_commands(client)
  local settings, settings_err = get_settings(client)
  if not settings then return nil, settings_err or "Invalid LTeX settings" end

  local lang_list = settings.notes_languages or settings.languages or {}

  local persisted = ltex_data.read_ltex_data()
  vim.iter(lang_list):each(function(lang)
    settings.dictionary[lang] = persisted.dictionary[lang] or {}
    settings.disabledRules[lang] = persisted.disabledRules[lang] or {}
    settings.hiddenFalsePositives[lang] = persisted.hiddenFalsePositives[lang] or {}
  end)

  local commands = {} ---@type table<string, fun(command: lsp.Command, context: lsp.HandlerContext)>

  vim.iter(specs):each(function(cmd, spec)
    ---@param command lsp.Command LTeX command containing items to persist.
    commands[cmd] = function(command) apply_command(client, settings, spec, command) end
  end)

  ---@param _ lsp.Command Command to execute.
  ---@param context lsp.HandlerContext Context for the command.
  commands["_ltex.pickLanguage"] = function(_, context) pick_language(client, settings, context.bufnr) end
  ---@param command lsp.Command Command with optional document parameters.
  ---@param context lsp.HandlerContext Context for the command.
  commands["_ltex.checkDocument"] = function(command, context) check_document(client, context.bufnr, command) end

  return commands
end

return {
  cmd = { "ltex-ls-plus" },
  filetypes = { "markdown", "tex" },
  single_file_support = true,
  init_options = { client = "Neovim" },
  ---@param client LtexClient
  on_attach = function(client)
    local commands, err = make_commands(client)
    if not commands then
      vim.notify(err or "Invalid LTeX settings", vim.log.levels.ERROR)
      return
    end

    client.commands = client.commands or {}
    vim.iter(commands):each(function(cmd, handler) client.commands[cmd] = handler end)
  end,
  settings = {
    ltex = {
      language = "en-US",
      languages = {},
      dictionary = {},
      disabledRules = {},
      hiddenFalsePositives = {},
      spellCheck = true,
      markdown = { nodes = { Link = "dummy" } },
    },
  },
}
