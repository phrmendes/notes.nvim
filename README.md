# notes.nvim

notes.nvim creates Markdown notes and daily journals. It also searches notes and supports Marksman and LTeX.

## Installation

Install the plugin with [vim.pack](https://neovim.io/doc/user/usr_05.html#vim.pack) on Neovim 0.13 or newer:

```lua
vim.pack.add({ "https://github.com/phrmendes/notes.nvim" })
```

Neovim 0.13 reads the `pkg.json` manifest. `vim.pack` does not install dependencies automatically.

Install [ripgrep](https://github.com/BurntSushi/ripgrep) for text search. [mini.pick](https://github.com/echasnovski/mini.nvim), [Marksman](https://github.com/artempyanykh/marksman), and [ltex-ls-plus](https://github.com/ltex-plus/ltex-ls-plus) are optional.

For Nix, add the plugin package from the flake:

```nix
inputs.notes.url = "github:phrmendes/notes.nvim";
# Add inputs.notes.packages.${pkgs.system}.notes-nvim to your Neovim plugins.
```

## Setup

```lua
require("notes").setup({ lsp = false })
```

Run `:Notes new` to create a note. Run `:checkhealth notes` to check the installation.

The default picker uses `vim.ui.select`. Set `picker = "mini"` for mini.pick and live grep, or provide a custom backend. Both built-in backends exclude hidden files and directories.

For configuration, journals, pickers, and LSP options, see [`:help notes`](doc/notes.txt).

## License

Apache-2.0. See [LICENSE](LICENSE).
