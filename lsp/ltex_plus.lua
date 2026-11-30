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
---@field setting string Settings key (e.g. "dictionary")
---@field arg_key string Command argument key (e.g. "words")
---@field msg string Notification message format (receives lang and joined items)

local ltex_data = require("notes.lsp.utils")
local ltex_path = vim.fs.joinpath(vim.fn.stdpath("data"), "ltex")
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

--- Write a category's full data to a JSON file.
---@param name string Category name
---@param data table<string, string[]> Map of language to items
---@return string|nil error Write error, or nil on success.
---@private
local function write(name, data)
  local ok, encoded = pcall(vim.json.encode, data)
  if not ok then return tostring(encoded) end

  local directory, err, code = vim.uv.fs_stat(ltex_path)
  if err ~= nil and code ~= "ENOENT" then return err end
  if not directory then
    local result
    ok, result = pcall(vim.fn.mkdir, ltex_path, "p")
    if not ok then return tostring(result) end
    if result ~= 1 and not vim.uv.fs_stat(ltex_path) then return "could not create " .. ltex_path end
  end

  local path = vim.fs.joinpath(ltex_path, name .. ".json")
  local link
  link, err, code = vim.uv.fs_lstat(path)
  if err ~= nil and code ~= "ENOENT" then return err end
  if link and link.type == "link" then
    local resolved
    resolved, err = vim.uv.fs_realpath(path)
    if err ~= nil then return err end
    if not resolved then return "Could not resolve LTeX data path" end
    path = resolved
  end

  local stat
  stat, err, code = vim.uv.fs_stat(path)
  if err ~= nil and code ~= "ENOENT" then return err end

  local fd, temporary = vim.uv.fs_mkstemp(vim.fs.joinpath(vim.fs.dirname(path), ".ltex-XXXXXX"))
  if not fd then return temporary or "could not create temporary file" end

  local failure
  if stat then
    local changed
    changed, err = vim.uv.fs_fchmod(fd, stat.mode % 512)
    if not changed then failure = err or "could not set temporary file permissions" end
  end

  local content, written = encoded .. "\n", nil
  if failure == nil then
    written, err = vim.uv.fs_write(fd, content, 0)
    failure = err
  end

  local closed, close_err = vim.uv.fs_close(fd)
  if failure == nil and not closed then failure = close_err or "could not close temporary file" end
  if failure == nil and written ~= #content then failure = "incomplete write" end

  if failure == nil then
    local renamed
    renamed, err = vim.uv.fs_rename(temporary, path)
    if not renamed then failure = err or "could not replace destination file" end
  end
  if failure ~= nil then
    local _, cleanup_err, cleanup_code = vim.uv.fs_unlink(temporary)
    if cleanup_err ~= nil and cleanup_code ~= "ENOENT" then vim.lsp.log.warn("[notes] temporary file cleanup failed: " .. cleanup_err) end
    return failure
  end
end

--- Reload ltex settings after a change. Strips `languages` and `notes_languages` from
--- the payload so ltex never sees the picker list — preventing it from skipping the
--- document check when the current `language` is a member of `languages`.
---@param client LtexClient LTeX client to notify.
---@param settings LtexSettings Settings to send.
---@private
local function reload_settings(client, settings)
  local payload = vim.tbl_extend("force", {}, settings)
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
  local cfg = package.loaded["notes.config"]
  local langs = (cfg and #cfg.ltex_languages > 0) and cfg.ltex_languages or settings.notes_languages or settings.languages or {}

  if #langs == 0 then
    vim.notify("ltex: no languages configured for picker", vim.log.levels.WARN)
    return
  end

  local items = vim.iter(langs):map(function(lang) return lang == settings.language and lang .. marker or lang end):totable()

  vim.ui.select(items, { prompt = "Language" }, function(choice)
    if not choice then return end
    if not vim.api.nvim_buf_is_valid(bufnr) or not vim.lsp.buf_is_attached(bufnr, client.id) then
      vim.notify("ltex-ls-plus not attached to this buffer", vim.log.levels.WARN)
      return
    end

    local lang = choice:gsub(vim.pesc(marker) .. "$", "")
    set_language(client, settings, lang)
  end)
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
---@param category string Settings key (e.g. "dictionary")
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

  err = write(category, updated)
  if err ~= nil then return err end
  settings[category] = updated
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

  vim.iter(ltex_data.read_ltex_data()):each(function(setting, langs)
    vim.iter(lang_list):each(function(lang) settings[setting][lang] = langs[lang] or {} end)
  end)

  local commands = {}

  vim.iter(specs):each(function(cmd, spec)
    --- Save LTeX items and reload settings.
    ---@param command lsp.Command LTeX command containing items to persist.
    commands[cmd] = function(command)
      local changed = false
      vim.iter(command.arguments[1][spec.arg_key]):each(function(lang, items)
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
  end)

  --- Select the LTeX language.
  ---@param _ lsp.Command Command to execute.
  ---@param context lsp.HandlerContext Context for the command.
  commands["_ltex.pickLanguage"] = function(_, context) pick_language(client, settings, context.bufnr) end
  --- Request an LTeX document check.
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
