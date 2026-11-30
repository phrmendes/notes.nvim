--- Shared utilities for the notes LSP module.
--- @module "notes.lsp.utils"

local ltex_path = vim.fs.joinpath(vim.fn.stdpath("data"), "ltex")

local utils = {}

--- Dispatch an LSP method call to the matching handler.
--- @param handlers table<string, function> Handlers indexed by LSP method.
--- @param method string LSP method name.
--- @param params any Parameters passed to the handler.
--- @param callback function|nil Response callback, or nil for a notification.
--- @return boolean handled True if a handler exists.
function utils.dispatch(handlers, method, params, callback)
  local handler = handlers[method]
  if not handler then return false end

  local responded = false
  --- Send at most one response to a request.
  --- @param err lsp.ResponseError|nil LSP error, or nil on success.
  --- @param result? any Response value, or nil.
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

--- Read all persisted ltex data (dictionary, disabledRules, hiddenFalsePositives).
--- @return table<string, table<string, string[]>> data Categories mapped to language entries.
function utils.read_ltex_data()
  local result = {}
  vim.iter({ "dictionary", "disabledRules", "hiddenFalsePositives" }):each(function(name)
    local data, err = utils.read_ltex_category(name)
    if err ~= nil then vim.notify(err, vim.log.levels.WARN) end
    result[name] = data or {}
  end)

  return result
end

return utils
