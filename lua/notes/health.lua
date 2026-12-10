--- Health check for notes.nvim
local health = {}

---@param path string|nil
local function check_directory(path)
  if path then
    local stat = vim.uv.fs_stat(path)

    if stat and stat.type == "directory" then
      vim.health.ok(string.format("Notes directory exists: %s", path))
    else
      vim.health.warn(string.format("Notes directory does not exist: %s", path))
    end
  else
    vim.health.error("Notes path not configured: run setup()")
  end
end

local function check_executables()
  ---@param bin string
  local function check(bin)
    if vim.fn.executable(bin) == 1 then
      vim.health.ok(string.format("%s found on PATH", bin))
    else
      vim.health.warn(string.format("%s not found on PATH", bin))
    end
  end
  vim.iter({ "marksman", "ltex-ls-plus" }):each(check)
end

local function check_ltex_data()
  local ltex_path = vim.fs.joinpath(vim.fn.stdpath("data"), "ltex")

  vim.iter({ "dictionary", "disabledRules", "hiddenFalsePositives" }):each(function(cat)
    local path = vim.fs.joinpath(ltex_path, cat .. ".json")
    local stat = vim.uv.fs_stat(path)

    if stat then
      local size = stat.size or 0
      vim.health.ok(string.format("%s: %d bytes", cat, size))
    else
      vim.health.info(string.format("No %s file yet (first use)", cat))
    end
  end)
end

--- Check the notes.nvim runtime requirements.
function health.check()
  vim.health.start("notes.nvim")
  if vim.fn.has("nvim-0.13") == 1 then
    vim.health.ok("Neovim 0.13 or newer")
  else
    vim.health.error("Neovim 0.13 or newer is required")
  end

  local ok, config = pcall(require, "notes.config")
  if not ok then
    vim.health.error("Failed to load notes.config")
    return
  end

  check_directory(config.path)
  check_executables()
  check_ltex_data()

  vim.health.info("LSP attachment is buffer-scoped; diagnostics appear after attaching to a markdown/tex buffer")
end

return health
