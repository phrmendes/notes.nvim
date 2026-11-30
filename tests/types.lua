---@class NotesTestSet
---@field [string] NotesTestSet|fun()

---@class NotesTestLtexConfig
---@field cmd string[]
---@field filetypes string[]
---@field single_file_support boolean
---@field root_dir nil
---@field root_markers nil
---@field settings {ltex: LtexSettings}
---@field on_attach fun(client: NotesTestLtexClient, bufnr: integer)

---@class NotesTestMarksmanConfig
---@field cmd string[]
---@field filetypes string[]
---@field single_file_support boolean
---@field root_dir nil
---@field root_markers string[]
---@field on_attach nil
---@field on_init fun(client: table)

---@class NotesTestLtexClient
---@field id integer
---@field config NotesTestLtexConfig
---@field handlers table<string, fun()>
---@field commands table<string, fun(command: lsp.Command, context: lsp.HandlerContext)>
---@field notified {method: string, params: {settings: NotesJsonObject}}[]
---@field notify fun(self: NotesTestLtexClient, method: string, params: {settings: NotesJsonObject})
---@field request fun()
---@field exec_cmd fun(self: NotesTestLtexClient, command: lsp.Command, context: lsp.HandlerContext)
