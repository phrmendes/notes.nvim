--- Type definitions for notes.nvim
---
--- All `@class` definitions live here so they can be consulted from a single place.
--- Other files reference types by name; LuaLS resolves them via the workspace.

---@alias NotesPickerName "native"|"mini"
---@alias LtexCategory "dictionary"|"disabledRules"|"hiddenFalsePositives"
---@alias NotesJsonValue string|number|boolean|userdata|NotesJsonArray|NotesJsonObject|nil
---@alias NotesJsonArray NotesJsonValue[]
---@alias NotesJsonObject table<string, NotesJsonValue>

---@class UserConfig
---@field path? string Path to the notes directory
---@field picker? NotesPickerName|PickerBackend Picker backend name or custom backend
---@field lsp? false|NotesLspConfig LSP configuration
---@field journal? NotesJournalConfig Journal configuration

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

---@class NotesLtexData
---@field dictionary table<string, string[]>
---@field disabledRules table<string, string[]>
---@field hiddenFalsePositives table<string, string[]>

---@class NotesLtexLanguages
---@field default? string Starting language code (maps to ltex `language`, default: "en-US")
---@field additionals? string[] Extra languages shown in the picker

---@class NotesLtexPlusConfig
---@field enabled? boolean Configure ltex-ls-plus on setup. The server starts on demand (default: true)
---@field language? string Starting language code
---@field languages? NotesLtexLanguages Language configuration
---@field spellCheck? boolean Whether LTeX checks spelling
---@field markdown? NotesJsonObject Markdown parsing settings

---@class NotesResolvedLtexPlusConfig: NotesLtexPlusConfig
---@field notes_languages? string[] Picker language list
---@field dictionary? table<string, string[]> Words per language
---@field disabledRules? table<string, string[]> Disabled rules per language
---@field hiddenFalsePositives? table<string, string[]> Hidden false positives per language

---@class NotesMarksmanConfig
---@field enabled? boolean Enable marksman LSP on setup (default: true)

---@alias NotesLspParams lsp.InitializeParams|lsp.CodeActionParams|lsp.ExecuteCommandParams|nil
---@alias NotesLspResult lsp.InitializeResult|lsp.CodeAction[]|table<string, boolean>|nil
---@alias NotesLspCallback fun(err: lsp.ResponseError|nil, result: NotesLspResult)
---@alias NotesLspHandler fun(params: NotesLspParams, callback: NotesLspCallback|nil)

---@class NotesLspUtils
---@field dispatch fun(handlers: table<string, NotesLspHandler>, method: string, params: NotesLspParams, callback: NotesLspCallback|nil): boolean
---@field command_buffer fun(arguments: lsp.LSPAny[]|nil): integer|nil
---@field command_entries fun(command: lsp.Command, key: string): table<string, string[]>|nil
---@field read_ltex_category fun(name: string): table<string, string[]>|nil, string|nil
---@field write_ltex_category fun(name: string, data: table<string, string[]>): string|nil
---@field read_ltex_data fun(): NotesLtexData

---@class notes.lsp.Server
---@field request fun(method: string, params: NotesLspParams, callback: NotesLspCallback): boolean
---@field notify fun(method: string, params: NotesLspParams): boolean
---@field is_closing fun(): boolean
---@field terminate fun(): nil

---@class NotesLspConfig
---@field marksman? boolean|NotesMarksmanConfig Auto-enable marksman LSP on setup (default: true)
---@field ltex_plus? boolean|NotesLtexPlusConfig Configure ltex-ls-plus on setup. The server starts on demand (default: true)

---@class NotesResolvedConfig
---@field path string
---@field picker NotesPickerName|PickerBackend
---@field journal NotesJournalConfig
---@field lsp false|NotesLspConfig
