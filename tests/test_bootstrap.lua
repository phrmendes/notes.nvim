local test = require("mini.test")
local eq = test.expect.equality
---@type table<string, fun()>
local T = test.new_set()

T["parent and child load the checkout instead of an installed module"] = function()
  local root = vim.fn.tempname()
  local result_file = vim.fs.joinpath(root, "result.json")
  local fake = vim.fs.joinpath(root, "data", "nvim", "site", "pack", "example", "start", "notes.nvim", "lua", "notes")
  vim.fn.mkdir(fake, "p")
  vim.fn.writefile({ "return { normalize = function() return 'installed plugin' end }" }, vim.fs.joinpath(fake, "utils.lua"))
  local script = vim.fs.joinpath(root, "probe.lua")
  vim.fn.writefile({
    [[local function source() return debug.getinfo(require("notes.utils").normalize, "S").source:sub(2) end]],
    [[local parent = source()]],
    [[local child = MiniTest.new_child_neovim()]],
    [[child.start({ "-u", "scripts/init.lua" })]],
    [=[local child_source = child.lua_get([[debug.getinfo(require("notes.utils").normalize, "S").source:sub(2)]])]=],
    [[child.stop()]],
    string.format([[vim.fn.writefile({ vim.json.encode({ parent = parent, child = child_source }) }, %q)]], result_file),
    [[vim.cmd("qa!")]],
  }, script)
  local process = vim
    .system({ vim.v.progpath, "--headless", "--noplugin", "-u", "scripts/init.lua", "-l", script }, {
      env = {
        HOME = root,
        XDG_DATA_HOME = vim.fs.joinpath(root, "data"),
        XDG_CONFIG_HOME = vim.fs.joinpath(root, "config"),
        XDG_STATE_HOME = vim.fs.joinpath(root, "state"),
        XDG_CACHE_HOME = vim.fs.joinpath(root, "cache"),
      },
      text = true,
    })
    :wait(15000)
  local result = vim.fn.filereadable(result_file) == 1 and vim.json.decode(vim.fn.readfile(result_file)[1]) or {}
  vim.fn.delete(root, "rf")

  assert(process.code == 0, process.stderr)
  local expected = vim.fs.joinpath(vim.uv.cwd(), "lua", "notes", "utils.lua")
  eq(result, { parent = expected, child = expected })
end

---@type {name: string, code: integer}[]
local cases = { { name = "on success", code = 0 }, { name = "after a test failure", code = 17 } }
vim.iter(cases):each(function(case)
  T["test runner isolates and removes its HOME and XDG directories " .. case.name] = function()
    local root = vim.fn.tempname()
    local bin = vim.fs.joinpath(root, "bin")
    local marker = vim.fs.joinpath(root, "environment")
    vim.fn.mkdir(bin, "p")
    local nvim = vim.fs.joinpath(bin, "nvim")
    vim.fn.writefile({
      "#!/bin/sh",
      'printf "%s\\n" "$HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_DIRS" "$XDG_CONFIG_DIRS" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" > "$NOTES_TEST_MARKER"',
      'exit "$NOTES_TEST_EXIT"',
    }, nvim)
    assert(vim.uv.fs_chmod(nvim, 493))
    local process = vim
      .system({ vim.fn.exepath("nu"), "--no-config-file", "scripts/test.nu" }, {
        env = {
          HOME = root,
          XDG_DATA_HOME = root,
          XDG_CONFIG_HOME = root,
          XDG_DATA_DIRS = root,
          XDG_CONFIG_DIRS = root,
          XDG_STATE_HOME = root,
          XDG_CACHE_HOME = root,
          PATH = bin .. ":" .. vim.env.PATH,
          NOTES_TEST_MARKER = marker,
          NOTES_TEST_EXIT = tostring(case.code),
        },
        text = true,
      })
      :wait(15000)
    local values = vim.fn.filereadable(marker) == 1 and vim.fn.readfile(marker) or {}
    local isolated = values[1]
    local remains = isolated and vim.uv.fs_stat(isolated) ~= nil or false
    vim.fn.delete(root, "rf")

    eq(process.code, case.code)
    eq(#values, 7)
    assert(isolated and isolated ~= root)
    eq(values, {
      isolated,
      vim.fs.joinpath(isolated, "data"),
      vim.fs.joinpath(isolated, "config"),
      vim.fs.joinpath(isolated, "system-data"),
      vim.fs.joinpath(isolated, "system-config"),
      vim.fs.joinpath(isolated, "state"),
      vim.fs.joinpath(isolated, "cache"),
    })
    eq(remains, false)
  end
end)

T["test runner removes its isolated directory when Neovim cannot start"] = function()
  local root = vim.fn.tempname()
  local temporary = vim.fs.joinpath(root, "tmp")
  local bin = vim.fs.joinpath(root, "bin")
  vim.fn.mkdir(temporary, "p")
  vim.fn.mkdir(bin, "p")
  assert(vim.uv.fs_symlink(vim.fn.exepath("nu"), vim.fs.joinpath(bin, "nu")))
  local process = vim
    .system({ vim.fn.exepath("nu"), "--no-config-file", "scripts/test.nu" }, {
      env = { HOME = root, XDG_DATA_HOME = root, XDG_CONFIG_HOME = root, XDG_STATE_HOME = root, XDG_CACHE_HOME = root, TMPDIR = temporary, PATH = bin },
      text = true,
    })
    :wait(15000)
  local leftovers = vim.iter(vim.fs.dir(temporary)):totable()
  vim.fn.delete(root, "rf")

  assert(process.code ~= 0)
  assert(process.stderr:find("nvim", 1, true))
  eq(leftovers, {})
end

return T
