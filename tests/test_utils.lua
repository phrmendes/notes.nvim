local test = require("mini.test")
local utils = require("notes.utils")
local test_utils = dofile("tests/utils.lua")
local new_set, eq = test.new_set, test.expect.equality
local p = test_utils.patterns

---@type NotesTestSet
local T = new_set()

local normalize_cases = new_set() ---@type table<string, fun()>
T["normalize"] = normalize_cases
vim
  .iter({
    { "converts to lowercase", "HELLO", "hello" },
    { "replaces spaces with hyphens", "hello world", "hello-world" },
    { "removes special characters", "Café & bistro", "cafe-bistro" },
    { "handles accented characters 1", "São Paulo", "sao-paulo" },
    { "handles accented characters 2", "Tést Title", "test-title" },
    { "handles umlauts 1", "Müller", "muller" },
    { "handles umlauts 2", "Straße", "strasse" },
    { "handles uppercase accents", "Água", "agua" },
    { "handles uppercase accented latin", "Évora", "evora" },
  })
  :each(function(case)
    normalize_cases[case[1]] = function() eq(utils.normalize(case[2]), case[3]) end
  end)

local create_tags_cases = new_set() ---@type table<string, fun()>
T["create_tags"] = create_tags_cases
vim
  .iter({
    { "comma-separated", "a, b, c", ",", "#a, #b, #c" },
    { "trims whitespace", "a ,  b  ,c", ",", "#a, #b, #c" },
    { "semicolon separator", "one;two;three", ";", "#one, #two, #three" },
    { "trims tabs and newlines", "\talpha\n, \nbeta\t", ",", "#alpha, #beta" },
    { "empty input has no tags", "", ",", "" },
    { "repeated separators have no empty tags", ",alpha,,beta,", ",", "#alpha, #beta" },
    { "whitespace-only token remains a tag", "alpha, \t\n ,beta", ",", "#alpha, #, #beta" },
  })
  :each(function(case)
    create_tags_cases[case[1]] = function() eq(utils.create_tags(case[2], case[3]), case[4]) end
  end)

local generate_id_cases = new_set() ---@type table<string, fun()>
T["generate_id"] = generate_id_cases
vim
  .iter({
    { "generates correct length char id", 4, true, 4, "^[A-Z]+$" },
    { "generates correct length digit id", 6, false, 6, "^[0-9]+$" },
  })
  :each(function(case)
    generate_id_cases[case[1]] = function()
      local id = utils.generate_id(case[2], case[3])

      eq(#id, case[4])
      eq(id:match(case[5]) ~= nil, true)
    end
  end)

T["generate_file_id"] = new_set()

T["generate_file_id"]["returns correct format YYYYMMDDXXXX"] = function()
  local file_id = utils.generate_file_id()

  eq(#file_id, 12)
  eq(file_id:match(p.date_prefix) ~= nil, true)
  eq(file_id:match(p.id_suffix .. "$") ~= nil, true)
end

local parse_date_cases = new_set() ---@type table<string, fun()>
T["parse_date"] = parse_date_cases
vim
  .iter({
    { "parses valid YYYY-MM-DD", "2026-01-15", true },
    { "returns nil for invalid format", "2026/01/15", false },
    { "returns nil for Feb 30", "2026-02-30", false },
    { "returns nil for Apr 31", "2026-04-31", false },
    { "returns nil for month 13", "2026-13-01", false },
    { "returns nil for month 0", "2026-00-01", false },
    { "returns nil for day 0", "2026-01-00", false },
  })
  :each(function(case)
    parse_date_cases[case[1]] = function()
      local result = utils.parse_date(case[2])

      eq((result ~= nil), case[3])
    end
  end)

T["mkdirp"] = new_set()

T["mkdirp"]["returns true when creating new directory"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")

  local result = utils.mkdirp(vim.fs.joinpath(temp_dir, "fresh"))

  eq(result, true)
  eq(vim.uv.fs_stat(vim.fs.joinpath(temp_dir, "fresh")) ~= nil, true)
end

T["mkdirp"]["returns false when directory already exists"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")

  local result = utils.mkdirp(temp_dir)

  eq(result, false)
end

T["mkdirp"]["creates nested parent directories"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")
  local deep = vim.fs.joinpath(temp_dir, "a", "b", "c")

  utils.mkdirp(deep)

  eq(vim.uv.fs_stat(deep) ~= nil, true)
  eq(vim.uv.fs_stat(vim.fs.dirname(deep)) ~= nil, true)
  eq(vim.uv.fs_stat(vim.fs.dirname(vim.fs.dirname(deep))) ~= nil, true)
end

T["mkdirp"]["returns false when a parent is a file"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local file = vim.fs.joinpath(dir, "file")
  vim.fn.writefile({ "content" }, file)
  local original_notify, message = vim.notify, ""
  test_utils.patch(vim, "notify", function(value) message = tostring(value) end)
  local result, err = utils.mkdirp(vim.fs.joinpath(file, "child"))
  test_utils.patch(vim, "notify", original_notify)
  eq(result, false)
  eq(type(err), "string")
  eq(message:find("Failed to create directory", 1, true) ~= nil, true)
  eq(vim.fn.readfile(file), { "content" })
  vim.fn.delete(dir, "rf")
end

T["edit"] = new_set()

T["edit"]["preserves a real swap and recoverable changes after cancellation"] = function()
  local root = test_utils.temp_dir()
  local file = vim.fs.joinpath(root, "note.md")
  local marker = vim.fs.joinpath(root, "swap-path")
  local result_file = vim.fs.joinpath(root, "result.json")
  local recovered = vim.fs.joinpath(root, "recovered")
  local writer_script = vim.fs.joinpath(root, "writer.lua")
  local opener_script = vim.fs.joinpath(root, "opener.lua")
  vim.fn.writefile({ "original" }, file)
  vim.fn.writefile({
    "vim.o.directory = " .. vim.inspect(root),
    "vim.cmd.edit(" .. vim.inspect(file) .. ")",
    [[vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved changes" })]],
    [[vim.cmd("preserve")]],
    "vim.fn.writefile({ vim.fn.swapname(0) }, " .. vim.inspect(marker) .. ")",
    [[vim.wait(60000, function() return false end, 50)]],
  }, writer_script)
  vim.fn.writefile({
    "vim.o.directory = " .. vim.inspect(root),
    [[local seen = false]],
    [[vim.api.nvim_create_autocmd("SwapExists", { callback = function() seen = true; vim.v.swapchoice = "q" end })]],
    "local err = require('notes.utils').edit(" .. vim.inspect(file) .. ")",
    "vim.fn.writefile({ vim.json.encode({ seen = seen, error = err or vim.NIL }) }, " .. vim.inspect(result_file) .. ")",
    [[vim.cmd("qa!")]],
  }, opener_script)

  local writer = vim.system({ vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-c", "luafile " .. vim.fn.fnameescape(writer_script) }, { text = true })
  local ok, result = xpcall(function()
    if not vim.wait(5000, function() return vim.uv.fs_stat(marker) ~= nil end, 10) then
      local failed = writer:wait(100)
      error("swap writer did not start: " .. failed.stderr)
    end
    local swap = vim.fn.readfile(marker)[1]
    assert(swap and swap ~= "" and vim.uv.fs_stat(swap), "swap file was not created")
    writer:kill(9)
    writer:wait(5000)

    local opened = vim.system({ vim.v.progpath, "--headless", "--noplugin", "-u", "scripts/init.lua", "-c", "luafile " .. vim.fn.fnameescape(opener_script) }, { text = true }):wait(5000)
    assert(opened.code == 0, opened.stderr)
    local status = vim.json.decode(vim.fn.readfile(result_file)[1])
    eq(status.seen, true)
    eq(vim.fn.readfile(file), { "original" })
    assert(vim.uv.fs_stat(swap), "swap disappeared after cancellation")

    local recovery = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "--cmd",
        "let &directory = " .. vim.fn.string(root),
        "-r",
        file,
        "-c",
        "lua vim.fn.writefile(vim.api.nvim_buf_get_lines(0, 0, -1, false), " .. vim.inspect(recovered) .. ")",
        "-c",
        "qa!",
      }, { cwd = root, text = true })
      :wait(5000)
    assert(recovery.code == 0, recovery.stderr)
    return vim.fn.readfile(recovered)
  end, debug.traceback)
  if not ok then
    pcall(writer.kill, writer, 9)
    writer:wait(5000)
  end
  vim.fn.delete(root, "rf")

  assert(ok, result)
  eq(result, { "unsaved changes" })
end

T["edit"]["opens paths with percent and hash characters"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")

  vim.iter({ "50%done.md", "a#b.md" }):each(function(name)
    local file_path = vim.fs.joinpath(temp_dir, name)
    vim.fn.writefile({ "# " .. name }, file_path)
    vim.cmd("enew")
    utils.edit(file_path)
    eq(vim.api.nvim_buf_get_name(0), file_path)
  end)
end

T["edit"]["returns and reports an open error once"] = function()
  local original_cmd, original_notify = vim.api.nvim_cmd, vim.notify
  local messages = {}
  test_utils.patch(vim.api, "nvim_cmd", function() error("edit failure") end)
  test_utils.patch(vim, "notify", function(message) table.insert(messages, message) end)
  local err = utils.edit(vim.fn.tempname() .. ".md")
  test_utils.patch(vim.api, "nvim_cmd", original_cmd)
  test_utils.patch(vim, "notify", original_notify)

  eq(type(err), "string")
  assert(err ~= nil)
  eq(err:find("edit failure", 1, true) ~= nil, true)
  eq(#messages, 1)
end

T["edit"]["reports an error when switching to a loaded buffer would hide changes"] = function()
  local child = test.new_child_neovim()
  child.start({ "-u", "scripts/init.lua" })
  local ok, result = pcall(
    child.lua,
    [[
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local path = vim.fs.joinpath(dir, "loaded.md")
    vim.fn.writefile({ "loaded file" }, path)
    local loaded = vim.fn.bufadd(path)
    vim.fn.bufload(loaded)
    vim.cmd("enew")
    vim.o.hidden = false
    local original = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(original, 0, -1, false, { "unsaved" })
    local messages = {}
    vim.notify = function(message) table.insert(messages, message) end
    local ok, err = pcall(require("notes.utils").edit, path)
    local result = { ok = ok, err = err or vim.NIL, messages = messages, current = vim.api.nvim_get_current_buf(), original = original, modified = vim.bo[original].modified }
    vim.fn.delete(dir, "rf")
    return result
  ]]
  )
  child.stop()
  assert(ok, result)

  eq(result.ok, true)
  eq(type(result.err), "string")
  eq(result.err:find("E37", 1, true) ~= nil, true)
  eq(#result.messages, 1)
  eq(result.current, result.original)
  eq(result.modified, true)
end

T["write_markdown_file"] = new_set()

T["write_markdown_file"]["returns the created path and an open error"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")
  local file_path = vim.fs.joinpath(temp_dir, "note.md")
  local original_cmd, original_notify = vim.api.nvim_cmd, vim.notify
  test_utils.patch(vim.api, "nvim_cmd", function() error("edit failure") end)
  test_utils.patch(vim, "notify", function() end)
  local path, err = utils.write_markdown_file(file_path, { "# New" }, "note", "wx")
  test_utils.patch(vim.api, "nvim_cmd", original_cmd)
  test_utils.patch(vim, "notify", original_notify)

  eq(path, file_path)
  eq(type(err), "string")
  assert(err ~= nil)
  eq(err:find("edit failure", 1, true) ~= nil, true)
  eq(vim.fn.readfile(file_path), { "# New" })
end

T["write_markdown_file"]["wx mode never truncates an existing file"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")
  local file_path = vim.fs.joinpath(temp_dir, "note.md")
  vim.fn.writefile({ "# Original" }, file_path)

  local written = utils.write_markdown_file(file_path, { "# Replacement" }, "note", "wx")

  eq(written, nil)
  eq(vim.fn.readfile(file_path), { "# Original" })
end

T["edit"]["switches to already-loaded buffer and reloads from disk"] = function()
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir, "p")
  local file_path = vim.fs.joinpath(temp_dir, "note.md")
  vim.fn.writefile({ "# Original" }, file_path)

  vim.cmd("edit " .. file_path)
  eq(vim.api.nvim_buf_get_name(0), file_path)

  vim.fn.writefile({ "# Modified on disk" }, file_path)

  utils.edit(file_path)
  eq(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "# Modified on disk")
end

return T
