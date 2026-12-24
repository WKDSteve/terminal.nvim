---@module 'terminal.output'
--- `output`: what a terminal printed, as the reading copy of casedesk.nvim's `:Log view` (filter, jumps,
--- spotlights) -- the action after a command ended.
---
--- Soft in one direction: without `:Log` (casedesk.nvim not installed) the action says so and does nothing else.
--- The text is the terminal buffer as it stands, written to a temporary `.log` file that `:Log view` opens;
--- the terminal itself stays as it is. Native terminals only: a multiplexer pane has no buffer (`adopt` shows
--- its screen).
---
--- Loaded by the facade (`terminal.output(target)` calls `run`); it needs the facade's internals through the
--- `host` table instead of requiring the facade back.
---@see terminal

local M = {}

--- The lines of a terminal buffer as a log file's lines: no control characters, no trailing blank lines.
---@param lines string[]
---@return string[]
function M.clean(lines)
  local out = {}
  for _, line in ipairs(lines) do
    out[#out + 1] = (line:gsub("%c", function(c)
      return c:byte() == 9 and "\t" or ""
    end))
  end
  while #out > 0 and out[#out] == "" do
    out[#out] = nil
  end
  return out
end

--- Open what terminal `target` printed in the reading copy (`:Log view`).
---@param host Terminal.Host
---@param target? Terminal.Target
---@return string|nil path The file the reading copy was opened on
---@return string|nil err
function M.run(host, target)
  local name, cwd_or_err, root = host.resolve(target)
  if not name then
    host.fail(cwd_or_err)
    return nil, cwd_or_err
  end
  -- An ended terminal is still registered (`close = "never"`), which is the point: `find_live` would not see it.
  local handle = host.state.registry:find(root, name)
  if not handle then
    local err = ("output: no terminal '%s' in this project"):format(name)
    host.fail(err)
    return nil, err
  end
  local bufnr = handle.bufnr
  if not (bufnr and vim.api.nvim_buf_is_valid(bufnr)) then
    local err = ("output: terminal '%s' lives in %s, which has no buffer to read (adopt shows its screen)"):format(
      name,
      handle.backend
    )
    host.fail(err)
    return nil, err
  end
  if vim.fn.exists(":Log") ~= 2 then
    local err = "output: the reading copy needs casedesk.nvim (:Log view); not installed"
    host.fail(err)
    return nil, err
  end
  local lines = M.clean(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  if #lines == 0 then
    local err = ("output: terminal '%s' printed nothing"):format(name)
    host.fail(err)
    return nil, err
  end
  local path = vim.fn.tempname() .. ".log"
  if vim.fn.writefile(lines, path) ~= 0 then
    local err = "output: cannot write " .. path
    host.fail(err)
    return nil, err
  end
  -- Table form: the path reaches `:Log` as one word. Its `<f-args>` keeps the backslash `fnameescape` puts before
  -- a `$`, `%` or `#`.
  local ok, cerr = pcall(vim.api.nvim_cmd, { cmd = "Log", args = { "view", path } }, {})
  if not ok then
    local err = "output: :Log view failed: " .. tostring(cerr)
    host.fail(err)
    return nil, err
  end
  return path, nil
end

return M
