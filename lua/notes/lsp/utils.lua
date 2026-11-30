--- Shared utilities for the notes LSP module.
--- @module "notes.lsp.utils"

local ltex_path = vim.fs.joinpath(vim.fn.stdpath("data"), "ltex")

local utils = {}

--- Dispatch an LSP method call to the matching handler.
--- @param handlers table<string, NotesLspHandler> Handlers indexed by LSP method.
--- @param method string LSP method name.
--- @param params NotesLspParams Parameters passed to the handler.
--- @param callback NotesLspCallback|nil Response callback, or nil for a notification.
--- @return boolean handled True if a handler exists.
function utils.dispatch(handlers, method, params, callback)
  local handler = handlers[method]

  if not handler then return false end

  local responded = false

  --- @param err lsp.ResponseError|nil LSP error, or nil on success.
  --- @param result? NotesLspResult Response value, or nil.
  ---@private
  local function respond(err, result)
    if responded then return end

    responded = true
    if callback then callback(err, result) end
  end

  local ok, err = pcall(handler, params, callback and respond or nil)

  if not ok then
    if callback and not responded then
      respond({ code = vim.lsp.protocol.ErrorCodes.InternalError, message = tostring(err) })
      return true
    end

    vim.notify("[notes.lsp] handler error (" .. method .. "): " .. tostring(err), vim.log.levels.ERROR)
  end

  return true
end

---@param arguments lsp.LSPAny[]|nil
---@return integer|nil buffer
function utils.command_buffer(arguments)
  if arguments ~= nil and (type(arguments) ~= "table" or not vim.islist(arguments)) then return end

  local argument = arguments and arguments[1]
  if argument == nil then argument = {} end
  if type(argument) ~= "table" then return end

  local uri = rawget(argument, "uri")
  if uri ~= nil and type(uri) ~= "string" then return end

  return uri and uri ~= "" and vim.uri_to_bufnr(uri) or vim.api.nvim_get_current_buf()
end

---@param command lsp.Command
---@param key string
---@return table<string, string[]>|nil
function utils.command_entries(command, key)
  local arguments = command.arguments
  local payload = type(arguments) == "table" and arguments[1] or nil
  local entries = type(payload) == "table" and rawget(payload, key) or nil ---@type NotesJsonValue

  if type(entries) ~= "table" or (vim.islist(entries) and not vim.tbl_isempty(entries)) then return end

  local valid = vim.iter(pairs(entries)):all(function(lang, items)
    return type(lang) == "string" and lang ~= "" and type(items) == "table" and vim.islist(items) and vim.iter(items):all(function(item) return type(item) == "string" end)
  end)

  if not valid then return end

  local result = {} ---@type table<string, string[]>

  vim.iter(pairs(entries)):each(function(lang, items)
    if type(lang) == "string" and type(items) == "table" then result[lang] = vim.list_slice(items) end
  end)

  return result
end

--- Read one persisted LTeX category.
--- @param name string Persisted category name.
--- @return table<string, string[]>|nil data Language entries, or nil on failure. Empty if the file is absent.
--- @return string|nil error Read or validation error, or nil on success.
function utils.read_ltex_category(name)
  local path = vim.fs.joinpath(ltex_path, name .. ".json")
  local stat, err, code = vim.uv.fs_stat(path)

  if err ~= nil and code ~= "ENOENT" then return nil, "Failed to read " .. path .. ": " .. tostring(err) end
  if not stat then return {} end

  local ok, content = pcall(vim.fn.readfile, path)
  if not ok then return nil, "Failed to read " .. path .. ": " .. tostring(content) end

  local data
  ok, data = pcall(vim.json.decode, table.concat(content, "\n"))
  if not ok or type(data) ~= "table" or vim.islist(data) then return nil, "Invalid LTeX data: " .. path end

  local valid = vim.iter(pairs(data)):all(function(language, values)
    return type(language) == "string" and vim.islist(values) and vim.iter(values):all(function(value) return type(value) == "string" end)
  end)

  if not valid then return nil, "Invalid LTeX data: " .. path end

  return data
end

---@param name string
---@return string|nil path
---@return string|nil error
local function destination(name)
  local directory, err, code = vim.uv.fs_stat(ltex_path)

  if err ~= nil and code ~= "ENOENT" then return nil, err end

  if not directory then
    local ok, result = pcall(vim.fn.mkdir, ltex_path, "p")
    if not ok then return nil, tostring(result) end
    if result ~= 1 and not vim.uv.fs_stat(ltex_path) then return nil, "could not create " .. ltex_path end
  end

  local path = vim.fs.joinpath(ltex_path, name .. ".json")
  local link
  link, err, code = vim.uv.fs_lstat(path)

  if err ~= nil and code ~= "ENOENT" then return nil, err end

  if link and link.type == "link" then
    local resolved
    resolved, err = vim.uv.fs_realpath(path)
    if err ~= nil then return nil, err end
    if not resolved then return nil, "Could not resolve LTeX data path" end
    path = resolved
  end

  return path
end

---@param path string
---@param encoded string
---@return string|nil error
local function replace(path, encoded)
  local stat, err, code = vim.uv.fs_stat(path)

  if err ~= nil and code ~= "ENOENT" then return err end

  local fd, temporary = vim.uv.fs_mkstemp(vim.fs.joinpath(vim.fs.dirname(path), ".ltex-XXXXXX"))

  if not fd then return temporary or "could not create temporary file" end

  local failure = nil ---@type string|nil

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

--- Write a category's full data to a JSON file.
---@param name string Category name.
---@param data table<string, string[]> Map of language to items.
---@return string|nil error Write error, or nil on success.
function utils.write_ltex_category(name, data)
  local ok, encoded = pcall(vim.json.encode, data)
  if not ok then return tostring(encoded) end

  local path, err = destination(name)
  if not path then return err end

  return replace(path, encoded)
end

--- Read all persisted ltex data (dictionary, disabledRules, hiddenFalsePositives).
--- @return NotesLtexData data Categories mapped to language entries.
function utils.read_ltex_data()
  ---@param name LtexCategory
  ---@return table<string, string[]>
  local function read(name)
    local data, err = utils.read_ltex_category(name)
    if err ~= nil then vim.notify(err, vim.log.levels.WARN) end
    return data or {}
  end

  return {
    dictionary = read("dictionary"),
    disabledRules = read("disabledRules"),
    hiddenFalsePositives = read("hiddenFalsePositives"),
  }
end

return utils
