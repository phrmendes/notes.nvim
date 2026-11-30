--- Type definitions for notes.nvim
---
--- All `@class` definitions live here so they can be consulted from a single place.
--- Other files reference types by name; LuaLS resolves them via the workspace.

---@class UserConfig
---@field path string Path to the notes directory
---@field picker string Picker backend name
---@field lsp NotesLspConfig | nil LSP configuration
---@field journal NotesJournalConfig | nil Journal configuration

---@class NotesGrepMatch
---@field path string
---@field lnum integer
---@field text? string

---@class PickerBackend
---@field files fun(items: string[], dir: string, on_choice: fun(choice: string|nil))
---@field grep fun(dir: string, glob: string, on_choice: fun(choice: NotesGrepMatch|string|nil))

---@class NotesJournalConfig
---@field path string | nil
---@field title_format? string

---@class NotesLtexLanguages
---@field default? string Starting language code (maps to ltex `language`, default: "en-US")
---@field additionals? string[] Extra languages shown in the picker

---@class NotesLtexPlusConfig
---@field enabled? boolean Configure ltex-ls-plus on setup. The server starts on demand (default: true)
---@field languages? NotesLtexLanguages Language configuration

---@class NotesMarksmanConfig
---@field enabled? boolean Enable marksman LSP on setup (default: true)

--- In-process LSP server stub passed to vim.lsp.start.
--- @class notes.lsp.Server
--- @field request fun(method: string, params: table, callback: function): boolean
--- @field notify fun(method: string, params: table): boolean
--- @field is_closing fun(): boolean
--- @field terminate fun(): nil

---@class NotesLspConfig
---@field marksman boolean | NotesMarksmanConfig Auto-enable marksman LSP on setup (default: true)
---@field ltex_plus boolean | NotesLtexPlusConfig Configure ltex-ls-plus on setup. The server starts on demand (default: true)
