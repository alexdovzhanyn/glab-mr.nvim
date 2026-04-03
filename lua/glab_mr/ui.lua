local util = require("glab_mr.util")

local M = {}

function M.error(msg)
  vim.notify(msg, vim.log.levels.ERROR)
end

function M.info(msg)
  vim.notify(msg, vim.log.levels.INFO)
end

local function open_float(title, lines, opts)
  opts = opts or {}
  lines = lines or {}

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = true
  vim.bo[buf].filetype = opts.filetype or "markdown"

  if title and title ~= "" then
    table.insert(lines, 1, ("# %s"):format(title))
    table.insert(lines, 2, "")
  end

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  local width = math.min(vim.o.columns - 4, opts.width or 100)
  local height = math.min(vim.o.lines - 6, opts.height or math.max(10, math.floor(vim.o.lines * 0.5)))
  local row = math.floor((vim.o.lines - height) / 2 - 1)
  local col = math.floor((vim.o.columns - width) / 2)

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    style = "minimal",
    border = opts.border or "rounded",
    width = width,
    height = height,
    row = math.max(row, 0),
    col = math.max(col, 0),
  })

  return buf, win
end

function M.output(title, lines, opts)
  local buf, win = open_float(title, lines, opts)
  vim.keymap.set("n", "q", function()
    pcall(vim.api.nvim_win_close, win, true)
  end, { buffer = buf, nowait = true, silent = true })
  return buf, win
end

function M.input_float(prompt, opts, cb)
  opts = opts or {}
  local default = opts.default or ""
  local required = opts.required == true

  local lines = {
    prompt or "Input:",
    "",
    default,
    "",
    "Keys: `<Enter>` submit, `q` cancel",
  }

  local buf, win = open_float(nil, lines, {
    filetype = opts.filetype or "markdown",
    height = opts.height or 7,
    width = opts.width or 80,
    border = opts.border or "rounded",
  })

  vim.bo[buf].modifiable = true

  local done = false
  local function finish(val)
    if done then
      return
    end
    done = true
    pcall(vim.api.nvim_win_close, win, true)
    cb(val)
  end

  local function submit()
    local l = vim.api.nvim_buf_get_lines(buf, 2, 3, false)[1] or ""
    l = util.trim(l)
    if l == "" then
      l = util.trim(default)
    end
    if required and l == "" then
      vim.notify("Value is required.", vim.log.levels.WARN)
      return
    end
    finish(l)
  end

  local function cancel()
    finish(nil)
  end

  vim.keymap.set("n", "q", cancel, { buffer = buf, nowait = true, silent = true })
  vim.keymap.set({ "n", "i" }, "<C-c>", cancel, { buffer = buf, nowait = true, silent = true })
  vim.keymap.set("n", "<CR>", submit, { buffer = buf, nowait = true, silent = true })
  vim.keymap.set("i", "<CR>", function()
    vim.cmd("stopinsert")
    submit()
  end, { buffer = buf, nowait = true, silent = true })

  vim.api.nvim_win_set_cursor(win, { 3, #default })
  -- Ensure we always start in normal mode (e.g. when invoked from Telescope).
  vim.cmd("stopinsert")
end

function M.confirm(spec, cmd_str, cb)
  local lines = {
    ("- **Source**: `%s`"):format(spec.source_branch),
    ("- **Target**: `%s`"):format(spec.target_branch),
    ("- **Assignee**: `%s`"):format(spec.assignee or ""),
    ("- **Reviewer**: `%s`"):format(spec.reviewer or ""),
    ("- **Title**: %s"):format(spec.title or ""),
    "",
    "```",
    cmd_str,
    "```",
    "",
    "Keys:",
    "- `q` cancel",
    "- `<Enter>` run",
  }

  local buf, win = open_float("Create merge request?", lines, { filetype = "markdown", height = 18 })

  local done = false
  local function finish(choice)
    if done then
      return
    end
    done = true
    pcall(vim.api.nvim_win_close, win, true)
    cb(choice)
  end

  vim.keymap.set("n", "q", function()
    finish("cancel")
  end, { buffer = buf, nowait = true, silent = true })
  vim.keymap.set("n", "<CR>", function()
    finish("run")
  end, { buffer = buf, nowait = true, silent = true })
end

local function input_required(prompt, default, cb)
  vim.ui.input({ prompt = prompt, default = default }, function(val)
    if val == nil then
      cb(nil)
      return
    end
    val = util.trim(val)
    if val == "" then
      val = default or ""
      val = util.trim(val)
    end
    if val == "" then
      input_required(prompt, default, cb)
      return
    end
    cb(val)
  end)
end

function M.collect_inputs(ctx, opts, cb)
  opts = opts or {}
  local default_title = opts.default_title
  if opts.title_from_branch == false then
    default_title = ctx.branch
  elseif not default_title or default_title == "" then
    default_title = ctx.branch
  end

  input_required(("MR title [%s]: "):format(default_title), default_title, function(title)
    if not title then
      cb(nil)
      return
    end

    vim.ui.input({ prompt = ("Reviewer [%s]: "):format(opts.default_reviewer or ""), default = opts.default_reviewer }, function(reviewer_val)
      if reviewer_val == nil then
        cb(nil)
        return
      end
      reviewer_val = util.trim(reviewer_val)
      if reviewer_val == "" then
        reviewer_val = util.trim(opts.default_reviewer or "")
      end

      vim.ui.input({ prompt = ("Assignee [%s]: "):format(opts.default_assignee or ""), default = opts.default_assignee }, function(assignee_val)
        if assignee_val == nil then
          cb(nil)
          return
        end
        assignee_val = util.trim(assignee_val)
        if assignee_val == "" then
          assignee_val = util.trim(opts.default_assignee or "")
        end

        cb({
          title = title,
          reviewer = reviewer_val,
          assignee = assignee_val,
        })
      end)
    end)
  end)
end

return M

