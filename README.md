# glab-mr.nvim

Vibe-coded tool to create GitLab merge requests from Neovim using `glab`, with a Telescope-driven UI.

## Requirements

- Neovim 0.9+
- [`glab`](https://gitlab.com/gitlab-org/cli) installed and authenticated
- `git`
- Dependencies:
  - `nvim-telescope/telescope.nvim`
  - `nvim-lua/plenary.nvim`

## Install (lazy.nvim)

```lua
{
  'alexdovzhanyn/glab-mr.nvim',
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-telescope/telescope.nvim",
  },
  opts = {},
  config = function(_, opts)
    require("glab_mr").setup(opts)
  end,
}
```

## Usage

- `:GlabMrCreate` — interactive MR creation wizard

Default mapping (can be disabled/changed via config):

- `<leader>mc` — create merge request

Wizard flow:

- Pick **target branch** from `origin/*` (Telescope). The guessed base branch is pre-selected.
- Enter **title** (floating window input).
- Enter **reviewer** and **assignee** (floating window inputs, prefilled with defaults).
- Confirm screen:
  - `q` cancel
  - `<Enter>` run
- Output screen:
  - `q` close
  - `o` open MR URL (when detected)
  - `y` copy MR URL (when detected)

## Configuration

```lua
require("glab_mr").setup({
  assignee = nil, -- string | function(ctx) -> string | nil
  reviewer = nil, -- string | function(ctx) -> string | nil
  remote = "origin",
  default_base = "auto", -- "auto" | string
  title_from_branch = true,
  ticket_pattern = "^[Hh][Uu][Bb]%-%d+",
  confirm_push = true,
  trigger_pipeline_after_create = false, -- when true: runs `glab ci run --branch <source>`
  keymaps = {
    create = "<leader>mc",
  },
})
```
