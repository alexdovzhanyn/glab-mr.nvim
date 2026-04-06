local M = {}

local defaults = {
  assignee = nil, -- string | fun(ctx): string|nil
  reviewer = nil, -- string | fun(ctx): string|nil
  remote = "origin",
  default_base = "auto", -- "auto" | string
  title_from_branch = true,
  ticket_pattern = "^[Hh][Uu][Bb]%-%d+",
  confirm_push = true,
  trigger_pipeline_after_create = false,
  keymaps = {
    create = "<leader>mc",
  },
}

M.opts = vim.deepcopy(defaults)

local did_set_keymaps = false

local function env_or(default_key, fallback)
  local v = vim.env[default_key]
  if v ~= nil and v ~= "" then
    return v
  end
  return fallback
end

local function resolve_maybe_fn(v, ctx)
  if type(v) == "function" then
    return v(ctx)
  end
  return v
end

local function set_default_keymaps()
  if did_set_keymaps then
    return
  end

  local km = M.opts.keymaps
  if km == false or km == nil then
    did_set_keymaps = true
    return
  end

  if type(km) == "table" and type(km.create) == "string" and km.create ~= "" then
    vim.keymap.set("n", km.create, "<cmd>GlabMrCreate<cr>", { silent = true, desc = "Glab MR: create" })
  end

  did_set_keymaps = true
end

function M.setup(opts)
  M.opts = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  set_default_keymaps()
  return M
end

function M.create()
  local ok_git, git = pcall(require, "glab_mr.git")
  if not ok_git then
    vim.notify("glab-mr.nvim requires plenary.nvim (dependency missing).", vim.log.levels.ERROR)
    return
  end
  local ok_ui, ui = pcall(require, "glab_mr.ui")
  if not ok_ui then
    vim.notify("glab-mr.nvim failed to load UI module.", vim.log.levels.ERROR)
    return
  end
  local ok_telescope, telescope = pcall(require, "glab_mr.telescope")
  if not ok_telescope then
    ui.error("glab-mr.nvim requires telescope.nvim (dependency missing).")
    return
  end
  local ok_runner, runner = pcall(require, "glab_mr.glab")
  if not ok_runner then
    ui.error("glab-mr.nvim failed to load glab runner module.")
    return
  end

  local ctx, err = git.collect_context({ remote = M.opts.remote })
  if not ctx then
    ui.error(err or "Failed to collect git context.")
    return
  end

  ctx.default_title = git.default_title_from_branch(ctx.branch, M.opts.ticket_pattern)

  ctx.defaults = {
    assignee = resolve_maybe_fn(M.opts.assignee, ctx) or env_or("GLAB_MR_ASSIGNEE", "adovzhanyn"),
    reviewer = resolve_maybe_fn(M.opts.reviewer, ctx) or env_or("GLAB_MR_REVIEWER", "yatharth-vataliya"),
  }

  telescope.pick_target_branch(ctx, { default_base = M.opts.default_base }, function(target_branch)
    if not target_branch or target_branch == "" then
      return
    end

    telescope.collect_inputs(ctx, {
      default_title = ctx.default_title,
      default_reviewer = ctx.defaults.reviewer,
      default_assignee = ctx.defaults.assignee,
    }, function(inputs)
      if not inputs then
        return
      end

      local spec = {
        cwd = ctx.repo_root,
        remote = ctx.remote,
        source_branch = ctx.branch,
        target_branch = target_branch,
        title = inputs.title,
        reviewer = inputs.reviewer,
        assignee = inputs.assignee,
      }

      runner.run_flow(ctx, spec, {
        confirm_push = M.opts.confirm_push,
        trigger_pipeline_after_create = M.opts.trigger_pipeline_after_create,
      })
    end)
  end)
end

return M

