vim.opt.runtimepath:prepend(vim.uv.cwd())
package.path = vim.fs.joinpath(vim.uv.cwd(), "lua", "?.lua") .. ";" .. vim.fs.joinpath(vim.uv.cwd(), "lua", "?", "init.lua") .. ";" .. package.path

local mini = assert(vim.env.MINI_NVIM, "MINI_NVIM is not set. Run this config inside devenv.")

vim.opt.runtimepath:append(mini)

require("mini.test").setup()
require("mini.doc").setup()
