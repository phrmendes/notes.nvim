local test = require("mini.test")
local eq = test.expect.equality

local utils = {}
local temp_dirs = {} ---@type string[]

--- Replace a table field for a test.
---@generic T
---@param t table
---@param k string
---@param v T|nil
utils.patch = function(t, k, v) rawset(t, k, v) end

--- Create a temporary directory for a test.
---@return string
utils.temp_dir = function()
  local dir = vim.fn.tempname()
  table.insert(temp_dirs, dir)
  vim.fn.mkdir(dir, "p")
  return dir
end

---@type { date_prefix: string, id_suffix: string, md_end: string }
utils.patterns = {
  date_prefix = "^%d%d%d%d%d%d%d%d",
  id_suffix = "[A-Z][A-Z][A-Z][A-Z]",
  md_end = "%.md$",
}

utils.mock = {}

--- Assert that a file exists
---@param child MiniTest.child
---@param file_path string
utils.assert_file_exists = function(child, file_path) eq(child.lua_get(string.format("vim.uv.fs_stat(%q) ~= nil", file_path)), true) end

--- Read file content
---@param child MiniTest.child
---@param file_path string
---@return string[]
utils.read_file = function(child, file_path) return child.lua_get(string.format("vim.fn.readfile(%q)", file_path)) end

--- Create note files in a directory
---@param child MiniTest.child
---@param dir string
---@param files table<string, string> filename -> content
utils.create_note_files = function(child, dir, files)
  ---@param filename string
  ---@param content string
  local function create(filename, content)
    local full_path = vim.fs.joinpath(dir, filename)
    vim.fn.mkdir(vim.fs.dirname(full_path), "p")
    ---@param line string
    ---@return string
    local function quote(line) return string.format("%q", line) end
    local content_table = vim.iter(vim.split(content, "\n")):map(quote):totable()

    child.lua(string.format("vim.fn.writefile({ %s }, %q)", table.concat(content_table, ", "), full_path))
  end
  vim.iter(files):each(create)
end

--- Creates a child Neovim process with a test set pre-configured
--- with restart, cleanup, and stop hooks.
---@return MiniTest.child child The child Neovim process
---@return NotesTestSet T The test set with hooks configured
utils.new_child_set = function()
  local child = test.new_child_neovim()
  ---@type NotesTestSet
  local T = test.new_set({
    hooks = {
      pre_case = function() child.restart({ "-u", "scripts/init.lua" }) end,
      post_case = function()
        ---@param dir string
        local function remove(dir) vim.fn.delete(dir, "rf") end
        vim.iter(temp_dirs):each(remove)
        temp_dirs = {}
      end,
      post_once = function() child.stop() end,
    },
  })

  return child, T
end

--- Mock vim.ui.select to capture items without selecting
---@param child MiniTest.child
function utils.mock.select(child)
  child.lua([[
    _G.mocked_select = {}
    vim.ui.select = function(items, opts, callback) _G.mocked_select[1] = items end
  ]])
end

--- Get items captured by mock.select
---@param child MiniTest.child
---@return table
function utils.mock.select_items(child)
  child.lua("vim.wait(3000, function() return _G.mocked_select[1] ~= nil end)")
  return child.lua_get("_G.mocked_select[1]")
end

--- Mock vim.ui.input as cancelled (callback gets nil)
---@param child MiniTest.child
function utils.mock.cancel_input(child)
  child.lua([[
    vim.ui.input = function(_, callback) callback(nil) end
  ]])
end

--- Mock vim.ui.input with a single canned response
---@param child MiniTest.child
---@param response string
function utils.mock.input(child, response) utils.mock.sequential_input(child, { response }) end

--- Mock vim.ui.input with sequential responses
---@param child MiniTest.child
---@param responses string[]
function utils.mock.sequential_input(child, responses)
  ---@param response string
  ---@return string
  local function quote(response) return string.format("%q", response) end
  local quoted = vim.iter(responses):map(quote):totable()

  child.lua(string.format(
    [[
      _G.mock_input_calls = 0
      _G.mock_input_responses = { %s }
      vim.ui.input = function(opts, callback)
        _G.mock_input_calls = _G.mock_input_calls + 1
        callback(_G.mock_input_responses[_G.mock_input_calls])
      end
    ]],
    table.concat(quoted, ", ")
  ))
end

--- Mock vim.notify to capture messages without displaying
---@param child MiniTest.child
function utils.mock.notify(child)
  child.lua([[
    _G.mocked_notify = {}
    vim.notify = function(msg, level) _G.mocked_notify[1] = msg end
  ]])
end

--- Get the last message captured by mock.notify
---@param child MiniTest.child
---@return string|nil
function utils.mock.notify_message(child) return child.lua_get("_G.mocked_notify[1]") end

--- Mock vim.cmd to capture commands without executing
---@param child MiniTest.child
function utils.mock.cmd(child)
  child.lua([[
    _G.mocked_cmds = {}
    vim.api.nvim_cmd = function(cmd) table.insert(_G.mocked_cmds, { cmd = cmd.cmd, args = cmd.args, magic = cmd.magic }) end
    vim.cmd = function(cmd) table.insert(_G.mocked_cmds, { cmd = ":" .. tostring(cmd) }) end
  ]])
end

--- Get commands captured by mock.cmd
---@param child MiniTest.child
---@return table[]
function utils.mock.cmds(child) return child.lua_get("_G.mocked_cmds") or {} end

--- Setup notes configuration in the child process
---@param child MiniTest.child
---@param path string
---@param picker string|nil
utils.setup = function(child, path, picker)
  local opts = string.format("{ path = %q", path)
  if picker then opts = opts .. string.format(', picker = "%s"', picker) end
  opts = opts .. " }"
  child.lua(string.format([[require("notes.config").setup(%s)]], opts))
end

--- Stub mini.pick in the child with a recording mock
---@param child MiniTest.child
function utils.mock_mini_pick(child)
  child.lua([[
    _G.captured_start_name = nil
    _G.captured_start_items = nil
    _G.captured_globs = nil
    _G.captured_cwd = nil
    package.loaded["mini.pick"] = {
      start = function(opts)
        _G.captured_start_name = opts.source.name
        _G.captured_start_items = opts.source.items
        _G.captured_choose = opts.source.choose
      end,
      builtin = {
        grep_live = function(opts, source_opts)
          _G.captured_globs = opts.globs
          _G.captured_cwd = source_opts.source.cwd
          _G.captured_choose = source_opts.source.choose
        end,
      },
      default_show = function() end,
    }
  ]])
end

--- Glob journal entries in the child process
---@param child MiniTest.child
---@param temp_dir string
---@return string[]
utils.journal_glob = function(child, temp_dir)
  local pattern = vim.fs.joinpath(temp_dir, "journal")
  local files = child.lua_get(string.format("vim.fn.glob(%q .. '/*.md', 0, 1)", pattern)) ---@type string[]
  assert(vim.islist(files) and vim.iter(files):all(function(file) return type(file) == "string" end))
  return files
end

--- List Markdown files in the child process.
---@param child MiniTest.child
---@param dir string
---@return string[]
utils.glob_md = function(child, dir)
  local files = child.lua_get(string.format("vim.fn.glob(%q, 0, 1)", vim.fs.joinpath(dir, "*.md"))) ---@type string[]
  assert(vim.islist(files) and vim.iter(files):all(function(file) return type(file) == "string" end))
  return files
end

return utils
