--- In-process LSP server that orchestrates ltex-ls-plus.
---
--- Provides two code actions:
---   - "Enable spellcheck" / "Disable spellcheck" — attaches or detaches ltex-ls-plus.
---   - "Pick language" — opens the language picker (only when ltex is attached).
--- @module "notes.lsp"

local utils = require("notes.lsp.utils")
local Methods = vim.lsp.protocol.Methods

--- @class notes.lsp
local lsp = { handlers = {} }

--- Start the in-process notes server for the given buffer.
--- @param buf integer Buffer to attach to the server.
--- @return integer? client_id Client ID, or nil if the server does not start.
function lsp.start(buf)
  return vim.lsp.start({
    name = "notes",
    cmd = function(dispatchers)
      local closing = false
      return {
        request = function(method, params, callback) return utils.dispatch(lsp.handlers, method, params, callback) end,
        notify = function(method, params)
          if method == Methods.exit then
            closing = true
            dispatchers.on_exit(0, 15)
            return true
          end

          return utils.dispatch(lsp.handlers, method, params)
        end,
        is_closing = function() return closing end,
        terminate = function() closing = true end,
      }
    end,
  }, { bufnr = buf, silent = true })
end

--- Return the notes server capabilities.
--- @param _ lsp.InitializeParams Unused initialization parameters.
--- @param callback fun(err?: lsp.ResponseError, result: lsp.InitializeResult) Receives the server capabilities.
lsp.handlers[Methods.initialize] = function(_, callback)
  callback(nil, {
    serverInfo = { name = "notes", version = "1.0.0" },
    capabilities = {
      codeActionProvider = true,
      executeCommandProvider = { commands = { "notes.toggle_spellcheck", "notes.pick_language" } },
      textDocumentSync = 1,
    },
  })
end

--- Code actions: enable or disable ltex-ls-plus and pick language.
--- @param params lsp.CodeActionParams Document range for the action.
--- @param callback fun(err?: lsp.ResponseError, result: lsp.CodeAction[]) Receives the available code actions.
lsp.handlers[Methods.textDocument_codeAction] = function(params, callback)
  local uri = params.textDocument and params.textDocument.uri
  local bufnr = uri and uri ~= "" and vim.uri_to_bufnr(uri) or vim.api.nvim_get_current_buf()
  local ltex_attached = #vim.lsp.get_clients({ name = "ltex_plus", bufnr = bufnr }) > 0
  local title = ltex_attached and "Disable spellcheck (current: enabled)" or "Enable spellcheck (current: disabled)"

  local actions = {
    {
      title = title,
      command = {
        title = title,
        command = "notes.toggle_spellcheck",
        arguments = uri and { { uri = uri } } or {},
      },
    },
  }

  if ltex_attached then
    table.insert(actions, {
      title = "Pick language",
      command = {
        title = "Pick language",
        command = "notes.pick_language",
        arguments = uri and { { uri = uri } } or {},
      },
    })
  end

  callback(nil, actions)
end

--- Execute a notes command for the requested buffer.
--- @param params lsp.ExecuteCommandParams Command and optional document URI.
--- @param callback fun(err?: lsp.ResponseError, result: any) Receives the command response or an LSP error.
lsp.handlers[Methods.workspace_executeCommand] = function(params, callback)
  local argument = params.arguments and params.arguments[1]
  if argument == nil then argument = {} end
  if type(argument) ~= "table" then return callback({ code = vim.lsp.protocol.ErrorCodes.InvalidParams, message = "Invalid document URI" }, nil) end
  local uri = rawget(argument, "uri")
  if uri ~= nil and type(uri) ~= "string" then return callback({ code = vim.lsp.protocol.ErrorCodes.InvalidParams, message = "Invalid document URI" }, nil) end

  local bufnr = uri and uri ~= "" and vim.uri_to_bufnr(uri) or vim.api.nvim_get_current_buf()
  local client = vim.lsp.get_clients({ name = "ltex_plus", bufnr = bufnr })[1]

  if params.command == "notes.pick_language" then
    if not client then return callback({ code = vim.lsp.protocol.ErrorCodes.InvalidParams, message = "ltex-ls-plus not attached to this buffer" }, nil) end
    client:exec_cmd({ title = "Pick language", command = "_ltex.pickLanguage" }, { bufnr = bufnr })
    return callback(nil, {})
  end

  if client then
    -- Detach, do not stop: other buffers may share this client.
    vim.lsp.buf_detach_client(bufnr, client.id)
  else
    local ok, err = pcall(vim.lsp.start, vim.lsp.config.ltex_plus, { bufnr = bufnr })
    if not ok then vim.notify("Could not start ltex-ls-plus: " .. tostring(err), vim.log.levels.ERROR) end
  end

  callback(nil, {})
end

--- Acknowledge server shutdown.
--- @param _ any Unused shutdown parameters.
--- @param callback fun(err: lsp.ResponseError|nil, result: any) Receives the shutdown response.
lsp.handlers[Methods.shutdown] = function(_, callback) callback(nil, nil) end

return lsp
