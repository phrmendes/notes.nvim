-- Fix marksman's invalid `**/*.{}` glob (no `.marksman.toml`), which crashes
-- clients that parse it, for example mini.files.
-- https://github.com/artempyanykh/marksman/issues/469
-- Regression test: tests/test_lsp.lua
return {
  cmd = { "marksman", "server" },
  filetypes = { "markdown" },
  single_file_support = true,
  root_markers = { ".marksman.toml", ".git" },
  ---@param client vim.lsp.Client
  on_init = function(client)
    local ops = client.server_capabilities.workspace and client.server_capabilities.workspace.fileOperations
    ---@param filter lsp.FileOperationFilter
    local function fix_filter(filter)
      if filter.pattern and filter.pattern.glob == "**/*.{}" then filter.pattern.glob = "**/*.{md,markdown}" end
    end
    ---@param _ string
    ---@param spec lsp.FileOperationRegistrationOptions
    local function fix_operation(_, spec) vim.iter(spec.filters or {}):each(fix_filter) end
    vim.iter(ops or {}):each(fix_operation)
  end,
}
