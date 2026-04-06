local Job = require("plenary.job")

local git = require("glab_mr.git")
local ui = require("glab_mr.ui")
local util = require("glab_mr.util")

local M = {}

local function run_glab_async(args, cwd, cb)
  local result = { code = 0, stdout = {}, stderr = {} }

  Job:new({
    command = "glab",
    args = args,
    cwd = cwd,
    on_stdout = function(_, line)
      table.insert(result.stdout, line)
    end,
    on_stderr = function(_, line)
      table.insert(result.stderr, line)
    end,
    on_exit = function(_, code)
      result.code = code
      vim.schedule(function()
        cb(result)
      end)
    end,
  }):start()
end

local function build_glab_cmd(spec)
  local args = { "mr", "create" }
  if spec.assignee and spec.assignee ~= "" then
    vim.list_extend(args, { "--assignee", spec.assignee })
  end
  if spec.reviewer and spec.reviewer ~= "" then
    vim.list_extend(args, { "--reviewer", spec.reviewer })
  end
  vim.list_extend(args, {
    "--title",
    spec.title,
    "--description",
    spec.description or "",
    "--no-editor",
    "--yes",
    "--source-branch",
    spec.source_branch,
    "--target-branch",
    spec.target_branch,
  })
  return args
end

local function cmd_string(args)
  local cmd = { "glab" }
  for _, a in ipairs(args) do
    table.insert(cmd, a)
  end
  return util.cmd_to_string(cmd)
end

local function build_glab_pipeline_cmd(spec)
  return {
    "ci",
    "run",
    "--branch",
    spec.source_branch,
  }
end

local function show_job_output(title, res, extra_lines, opts)
  extra_lines = extra_lines or {}
  local lines = {}

  for _, l in ipairs(extra_lines) do
    table.insert(lines, l)
  end
  if #extra_lines > 0 then
    table.insert(lines, "")
  end

  if #res.stdout > 0 then
    table.insert(lines, "## stdout")
    table.insert(lines, "```")
    vim.list_extend(lines, res.stdout)
    table.insert(lines, "```")
    table.insert(lines, "")
  end

  if #res.stderr > 0 then
    table.insert(lines, "## stderr")
    table.insert(lines, "```")
    vim.list_extend(lines, res.stderr)
    table.insert(lines, "```")
  end

  return ui.output(title, lines, opts)
end

local function maybe_open_and_copy(buf, win, url)
  if not url then
    return
  end

  vim.keymap.set("n", "o", function()
    vim.ui.open(url)
  end, { buffer = buf, nowait = true, silent = true })

  vim.keymap.set("n", "y", function()
    vim.fn.setreg("+", url)
    vim.notify("Copied MR URL to clipboard.", vim.log.levels.INFO)
  end, { buffer = buf, nowait = true, silent = true })

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, {
    ("MR URL: %s"):format(url),
    "",
    "Keys: `o` open in browser, `y` copy URL, `q` close",
    "",
  })
  vim.bo[buf].modifiable = false
end

function M.run_flow(ctx, spec, opts)
  opts = opts or {}

  if vim.fn.executable("glab") ~= 1 then
    ui.error("glab not found. Install GitLab CLI first.")
    return
  end

  local args = build_glab_cmd(spec)
  local cmd_str = cmd_string(args)

  ui.confirm(spec, cmd_str, function(choice)
    if choice == "cancel" then
      return
    end

    local function after_push()
      ui.info("Creating merge request…")
      run_glab_async(args, ctx.repo_root, function(res)
        local combined = table.concat(res.stdout, "\n") .. "\n" .. table.concat(res.stderr, "\n")
        local url = util.first_url(combined)

        local buf, win = show_job_output(
          res.code == 0 and "MR created" or "MR creation failed",
          res,
          { ("Command: `%s`"):format(cmd_str) },
          { filetype = "markdown" }
        )

        if res.code == 0 and url then
          maybe_open_and_copy(buf, win, url)
        end

        if res.code == 0 and opts.trigger_pipeline_after_create == true then
          local p_args = build_glab_pipeline_cmd(spec)
          local p_cmd_str = cmd_string(p_args)
          ui.info("Triggering pipeline…")
          run_glab_async(p_args, ctx.repo_root, function(p_res)
            show_job_output(
              p_res.code == 0 and "Pipeline triggered" or "Pipeline trigger failed",
              p_res,
              { ("Command: `%s`"):format(p_cmd_str) },
              { filetype = "markdown" }
            )
          end)
        end
      end)
    end

    if opts.confirm_push == false then
      after_push()
      return
    end

    local remote = ctx.remote
    local has_remote_ref = git.remote_branch_exists(ctx.repo_root, remote, ctx.branch)

    if not has_remote_ref then
      vim.ui.select({ "Yes", "No" }, { prompt = ("No %s/%s found. Push now?"):format(remote, ctx.branch) }, function(item)
        if item ~= "Yes" then
          after_push()
          return
        end
        ui.info("Pushing branch…")
        git.push_set_upstream(ctx.repo_root, remote, function(res)
          if res.code ~= 0 then
            show_job_output("git push failed", res, nil, { filetype = "markdown" })
            return
          end
          after_push()
        end)
      end)
      return
    end

    local counts = git.ahead_behind_counts(ctx.repo_root, remote, ctx.branch)
    if counts and counts.ahead and counts.ahead > 0 then
      vim.ui.select({ "Yes", "No" }, { prompt = ("Branch ahead of %s/%s by %d commit(s). Push now?"):format(remote, ctx.branch, counts.ahead) }, function(item)
        if item ~= "Yes" then
          after_push()
          return
        end
        ui.info("Pushing branch…")
        git.push(ctx.repo_root, remote, function(res)
          if res.code ~= 0 then
            show_job_output("git push failed", res, nil, { filetype = "markdown" })
            return
          end
          after_push()
        end)
      end)
      return
    end

    after_push()
  end)
end

return M

