local root = assert(vim.uv.cwd())
vim.opt.runtimepath:prepend(root)
package.path = vim.fs.joinpath(root, "lua", "?.lua") .. ";" .. vim.fs.joinpath(root, "lua", "?", "init.lua") .. ";" .. package.path

local mini = vim.env.MINI_NVIM ---@type string|nil
if not mini or mini == "" then error("MINI_NVIM is not set. Run this config inside devenv.") end

vim.opt.runtimepath:append(mini)

require("mini.test").setup()
require("mini.doc").setup()
