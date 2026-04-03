local git = require("glab_mr.git")
local util = require("glab_mr.util")
local ui = require("glab_mr.ui")

local M = {}

local function ensure_selection_visible(prompt_bufnr, selection_idx, action_state, actions)
  local ok_picker, picker = pcall(action_state.get_current_picker, prompt_bufnr)
  if not ok_picker or not picker then
    return
  end

  -- Make sure the selection is set (some versions ignore default_selection_index).
  if type(picker.set_selection) == "function" then
    pcall(picker.set_selection, picker, selection_idx)
  elseif type(picker.set_selection_index) == "function" then
    pcall(picker.set_selection_index, picker, selection_idx)
  end

  -- Force the results window to scroll so the selection is visible immediately.
  local rw = picker.results_win
  if rw and vim.api.nvim_win_is_valid(rw) then
    local row = nil
    if type(picker.get_selection_row) == "function" then
      local ok_row, sel_row = pcall(picker.get_selection_row, picker)
      if ok_row and type(sel_row) == "number" then
        row = sel_row
      end
    end

    row = tonumber(row) or selection_idx
    if row < 1 then
      row = 1
    end

    pcall(vim.api.nvim_win_set_cursor, rw, { row, 0 })
  end

  -- Fallback: some versions only scroll after a move event.
  pcall(actions.move_selection_next, prompt_bufnr)
  pcall(actions.move_selection_previous, prompt_bufnr)
end

function M.collect_inputs(ctx, opts, cb)
  opts = opts or {}

  local title_default = util.trim(opts.default_title or ctx.default_title or ctx.branch or "")
  local reviewer_default = util.trim(opts.default_reviewer or "")
  local assignee_default = util.trim(opts.default_assignee or "")

  ui.input_float("MR title", { default = title_default, required = true }, function(title)
    if title == nil then
      cb(nil)
      return
    end

    ui.input_float("Reviewer", { default = reviewer_default, required = false }, function(reviewer)
      if reviewer == nil then
        cb(nil)
        return
      end

      ui.input_float("Assignee", { default = assignee_default, required = false }, function(assignee)
        if assignee == nil then
          cb(nil)
          return
        end

        cb({
          title = util.trim(title or ""),
          reviewer = util.trim(reviewer or ""),
          assignee = util.trim(assignee or ""),
        })
      end)
    end)
  end)
end

function M.pick_target_branch(ctx, opts, cb)
  local ok_pickers, pickers = pcall(require, "telescope.pickers")
  local ok_finders, finders = pcall(require, "telescope.finders")
  local ok_conf, conf_mod = pcall(require, "telescope.config")
  local ok_actions, actions = pcall(require, "telescope.actions")
  local ok_action_state, action_state = pcall(require, "telescope.actions.state")

  if not (ok_pickers and ok_finders and ok_conf and ok_actions and ok_action_state) then
    vim.notify("glab-mr.nvim requires telescope.nvim to pick target branches.", vim.log.levels.ERROR)
    return
  end

  local conf = conf_mod.values

  opts = opts or {}
  local default_base = opts.default_base

  local branches, err = git.list_remote_branches(ctx.repo_root, ctx.remote, ctx.branch)
  if not branches then
    vim.notify(err or "Failed to list remote branches.", vim.log.levels.ERROR)
    return
  end

  local guessed = ctx.base_guess
  local wanted = (default_base and default_base ~= "auto") and default_base or guessed

  local default_idx = 1
  for i, b in ipairs(branches) do
    if b == wanted then
      default_idx = i
      break
    end
  end

  pickers
    .new({}, {
      prompt_title = ("Target branch (%s)"):format(ctx.remote),
      finder = finders.new_table({
        results = branches,
      }),
      sorter = conf.generic_sorter({}),
      default_selection_index = default_idx,
      attach_mappings = function(prompt_bufnr, _)
        local selected = false

        vim.schedule(function()
          ensure_selection_visible(prompt_bufnr, default_idx, action_state, actions)
          vim.defer_fn(function()
            ensure_selection_visible(prompt_bufnr, default_idx, action_state, actions)
          end, 10)
        end)

        actions.select_default:replace(function()
          local selection = action_state.get_selected_entry()
          selected = true
          actions.close(prompt_bufnr)
          cb(selection and selection[1] or nil)
        end)
        local function cancel()
          if selected then
            return
          end
          actions.close(prompt_bufnr)
          cb(nil)
        end

        local map = function(mode, lhs, rhs)
          vim.keymap.set(mode, lhs, rhs, { buffer = prompt_bufnr, nowait = true, silent = true })
        end

        map("i", "<esc>", cancel)
        map("i", "<C-c>", cancel)
        map("n", "q", cancel)
        return true
      end,
    })
    :find()
end

return M

