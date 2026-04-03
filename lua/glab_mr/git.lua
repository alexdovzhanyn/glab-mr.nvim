local Job = require("plenary.job")

local util = require("glab_mr.util")

local M = {}

local function run_git(args, opts)
  opts = opts or {}
  local cwd = opts.cwd
  local result = { code = 0, stdout = {}, stderr = {} }

  Job:new({
    command = "git",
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
    end,
  }):sync()

  return result
end

local function run_git_async(args, opts, cb)
  opts = opts or {}
  local cwd = opts.cwd
  local result = { code = 0, stdout = {}, stderr = {} }

  Job:new({
    command = "git",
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

local function default_cwd()
  local name = vim.api.nvim_buf_get_name(0)
  if name ~= nil and name ~= "" then
    return vim.fn.fnamemodify(name, ":p:h")
  end
  return vim.loop.cwd()
end

function M.repo_root(cwd)
  local r = run_git({ "rev-parse", "--show-toplevel" }, { cwd = cwd or default_cwd() })
  if r.code ~= 0 then
    return nil, "Not inside a git repository."
  end
  local root = util.trim((r.stdout[1] or ""))
  if root == "" then
    return nil, "Could not determine repo root."
  end
  return root
end

function M.current_branch(cwd)
  local r = run_git({ "branch", "--show-current" }, { cwd = cwd })
  if r.code ~= 0 then
    return nil, "Could not determine current branch."
  end
  local b = util.trim((r.stdout[1] or ""))
  if b == "" then
    return nil, "Could not determine current branch (detached HEAD?)."
  end
  return b
end

function M.default_title_from_branch(branch, ticket_pattern)
  local default_title = branch

  if not ticket_pattern or ticket_pattern == "" then
    return default_title
  end

  -- ticket_pattern is a Lua pattern (not Vim regex).
  -- Example: "^[Hh][Uu][Bb]%-%d+"
  local ticket = branch:match(ticket_pattern)
  if type(ticket) ~= "string" or ticket == "" then
    return default_title
  end

  -- Ensure the match is at the start (in case pattern isn't anchored).
  if branch:sub(1, #ticket) ~= ticket then
    return default_title
  end

  local rest = branch:sub(#ticket + 1)
  rest = rest:gsub("^%-", "")

  local ticket_upper = ticket:upper()
  default_title = "[" .. ticket_upper .. "]"
  if rest ~= "" then
    local rest_human = rest:gsub("%-", " ")
    default_title = default_title .. " " .. rest_human
  end

  return default_title
end

function M.guess_base_branch(cwd, branch, remote)
  remote = remote or "origin"

  local merge_ref = run_git({ "config", "--get", ("branch.%s.merge"):format(branch) }, { cwd = cwd })
  local remote_name = run_git({ "config", "--get", ("branch.%s.remote"):format(branch) }, { cwd = cwd })

  local merge_val = util.trim((merge_ref.stdout[1] or ""))
  local remote_val = util.trim((remote_name.stdout[1] or ""))

  if merge_val ~= "" and remote_val == remote and merge_val:match("^refs/heads/") then
    local base = merge_val:gsub("^refs/heads/", "")
    if base ~= "" and base ~= branch then
      return base
    end
  end

  local head = run_git({ "symbolic-ref", "--quiet", "--short", ("refs/remotes/%s/HEAD"):format(remote) }, { cwd = cwd })
  local head_val = util.trim((head.stdout[1] or ""))
  head_val = head_val:gsub("^" .. vim.pesc(remote) .. "/", "")
  if head_val ~= "" then
    return head_val
  end

  local has_master = run_git({ "show-ref", "--verify", "--quiet", ("refs/remotes/%s/master"):format(remote) }, { cwd = cwd })
  if has_master.code == 0 then
    return "master"
  end

  local has_main = run_git({ "show-ref", "--verify", "--quiet", ("refs/remotes/%s/main"):format(remote) }, { cwd = cwd })
  if has_main.code == 0 then
    return "main"
  end

  return "master"
end

function M.list_remote_branches(cwd, remote, current_branch)
  remote = remote or "origin"
  local r = run_git({
    "for-each-ref",
    ("refs/remotes/%s"):format(remote),
    "--format=%(refname:short)",
  }, { cwd = cwd })

  if r.code ~= 0 then
    return nil, table.concat(r.stderr, "\n")
  end

  local out = {}
  local head_ref = ("%s/HEAD"):format(remote)

  for _, ref in ipairs(r.stdout) do
    ref = util.trim(ref)
    if ref ~= "" and ref ~= head_ref then
      ref = ref:gsub("^" .. vim.pesc(remote) .. "/", "")
      if current_branch == nil or ref ~= current_branch then
        table.insert(out, ref)
      end
    end
  end

  table.sort(out)
  if #out == 0 then
    return nil, ("No remote branches found under %s."):format(remote)
  end

  return out
end

function M.remote_branch_exists(cwd, remote, branch)
  remote = remote or "origin"
  local r = run_git({ "show-ref", "--verify", "--quiet", ("refs/remotes/%s/%s"):format(remote, branch) }, { cwd = cwd })
  return r.code == 0
end

function M.ahead_behind_counts(cwd, remote, branch)
  remote = remote or "origin"
  local r = run_git({ "rev-list", "--left-right", "--count", ("%s/%s...HEAD"):format(remote, branch) }, { cwd = cwd })
  if r.code ~= 0 then
    return nil
  end
  local line = util.trim((r.stdout[1] or ""))
  local behind, ahead = line:match("^(%d+)%s+(%d+)$")
  if not behind or not ahead then
    return nil
  end
  return { behind = tonumber(behind), ahead = tonumber(ahead) }
end

function M.push_set_upstream(cwd, remote, cb)
  remote = remote or "origin"
  run_git_async({ "push", "-u", remote, "HEAD" }, { cwd = cwd }, cb)
end

function M.push(cwd, remote, cb)
  remote = remote or "origin"
  run_git_async({ "push" }, { cwd = cwd }, cb)
end

function M.collect_context(opts)
  opts = opts or {}
  local remote = opts.remote or "origin"
  local cwd = opts.cwd

  local root, err = M.repo_root(cwd)
  if not root then
    return nil, err
  end

  local branch, berr = M.current_branch(root)
  if not branch then
    return nil, berr
  end

  local base_guess = M.guess_base_branch(root, branch, remote)

  return {
    repo_root = root,
    branch = branch,
    remote = remote,
    base_guess = base_guess,
    default_title = branch,
  }
end

return M

