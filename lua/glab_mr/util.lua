local M = {}

function M.trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.shell_quote(s)
  if s == nil then
    return "''"
  end
  s = tostring(s)
  if s == "" then
    return "''"
  end
  -- POSIX-ish single-quote escaping: ' -> '\'' (close, escape, reopen)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

function M.cmd_to_string(cmd)
  local parts = {}
  for _, p in ipairs(cmd) do
    table.insert(parts, M.shell_quote(p))
  end
  return table.concat(parts, " ")
end

function M.first_url(text)
  if not text or text == "" then
    return nil
  end
  -- Prefer MR-like URLs if present
  local mr = text:match("(https?://%S+/%-/merge_requests/%d+)")
  if mr then
    return mr
  end
  mr = text:match("(https?://%S+/merge_requests/%d+)")
  if mr then
    return mr
  end
  return text:match("(https?://%S+)")
end

return M

