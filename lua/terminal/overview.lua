---@module 'terminal.overview'
--- A small window with the terminals of a project: number, name, state, and the command or the
--- directory of each; a digit goes there, `x` closes one, `+` starts one. Below them the keys that work
--- without this window and where the shell's cheatsheet is, both read from the configuration.
---
--- The keys act in the window the overview was opened from: it closes first, so a terminal takes the
--- place of the one the cursor was in.
---@see terminal.bar

local api, fn = vim.api, vim.fn
local bar = require("terminal.bar")

local M = {}

local NS = api.nvim_create_namespace("terminal.overview")

--- What Neovim shows of a row; nil fields are left out.
---@class Terminal.OverviewRow
---@field number integer
---@field text string
---@field state_from integer Byte range of the state in `text`
---@field state_to integer
---@field group string

---@class Terminal.OverviewState
---@field host Terminal.Project The project it shows; whatever it does is about this one
---@field win integer
---@field buf integer
---@field origin integer The window it was opened from
---@field typing boolean Whether that one was in terminal mode
---@field rows table<integer, Terminal.Handle> Line -> terminal

---@type Terminal.OverviewState|nil
local open = nil

---@type table<string, string>
local STATE_GROUPS = {
  output = "TerminalBarOutput",
  exited = "TerminalBarExited",
  pane = "TerminalBarPane",
}

---@internal
---@param text string
---@return string
local function clean(text)
  return (text:gsub("%c", " "))
end

---@internal
---@param h Terminal.Handle
---@return string
local function state_text(h)
  local state = bar.state_of(h)
  if state == "pane" then
    return h.backend .. " pane"
  elseif state == "exited" then
    return h.exit_code and ("ended (%d)"):format(h.exit_code) or "ended"
  end
  return state == "output" and "new output" or "running"
end

---@internal
--- The command of a `run` with `direct`, else the directory when it is not the project's.
---@param h Terminal.Handle
---@return string
local function detail_of(h)
  if h.rerun and h.cmd then
    local cmd = h.cmd
    return clean(type(cmd) == "table" and table.concat(cmd, " ") or tostring(cmd))
  end
  local as_is = { expand_env = false }
  if h.cwd and vim.fs.normalize(h.cwd, as_is) ~= vim.fs.normalize(h.root, as_is) then
    return clean(fn.fnamemodify(h.cwd, ":~"))
  end
  return ""
end

--- A key the way it is printed on a keyboard: "<A-h>" is "Alt-h".
---@param lhs string
---@return string
function M.key_label(lhs)
  return (lhs:gsub("^<[AaMm]%-(.+)>$", "Alt-%1"))
end

---@internal
--- The keys that work without the overview, the way to the shell's cheatsheet, and why an action has no
--- key.
---@return string[]
local function key_lines()
  local keymaps = require("terminal.bindings.keymaps")
  local out = {}
  local function label(action)
    local lhs = keymaps.key_of(action)
    return lhs and M.key_label(lhs)
  end
  local toggle, following, previous = label("toggle"), label("next"), label("prev")
  if toggle then
    out[#out + 1] = toggle .. "  hide this one"
  end
  local new = label("new")
  if new then
    out[#out + 1] = new .. "  new one"
  end
  -- The rest is bound in the terminals only (and in this window), so it is said to be.
  local inside = {}
  if following and previous then
    inside[#inside + 1] = ("%s / %s  next / previous"):format(following, previous)
  elseif following or previous then
    inside[#inside + 1] = following and following .. "  next" or previous .. "  previous"
  end
  local first, last = keymaps.goto_keys()
  if first and last then
    local digits = M.key_label(first)
    if last ~= first then
      digits = digits .. " … " .. M.key_label(last)
    end
    inside[#inside + 1] = digits .. "  go to that number"
  end
  local overview = label("overview")
  if overview then
    inside[#inside + 1] = overview .. "  open or close this"
  end
  if #inside > 0 then
    out[#out + 1] = "in a terminal only:"
    vim.list_extend(out, inside)
  end
  -- The cheatsheet is the shell's, not this window: its key, its command, or both.
  local cheat = label("cheatsheet")
  local commands = require("terminal.config").get("commands")
  if cheat then
    out[#out + 1] = cheat .. "  shell cheatsheet" .. (commands and " (:Terminal cheat)" or "")
  elseif commands then
    out[#out + 1] = ":Terminal cheat  shell cheatsheet"
  end
  for _, taken in ipairs(keymaps.taken()) do
    out[#out + 1] = ("%s is the key of `%s`, so `%s` has none"):format(
      M.key_label(taken.lhs),
      taken.by,
      taken.action
    )
  end
  return out
end

---@internal
--- `text` filled up to `cells`.
---@param text string
---@param cells integer
---@return string
local function pad(text, cells)
  return text .. (" "):rep(cells - fn.strdisplaywidth(text))
end

--- The lines of the overview, and what is marked in them.
---@param handles Terminal.Handle[]
---@param active integer|nil The buffer of the window it was opened from
---@return string[] lines
---@return Terminal.OverviewRow[] rows One per terminal, line for line from the first
function M.lines(handles, active)
  local name_w, state_w, number_w = 0, 0, 3
  for _, h in ipairs(handles) do
    name_w = math.max(name_w, fn.strdisplaywidth(clean(h.name)))
    state_w = math.max(state_w, fn.strdisplaywidth(state_text(h)))
    number_w = math.max(number_w, #tostring(h.number) + 2)
  end
  local lines, rows = {}, {}
  for _, h in ipairs(handles) do
    local is_active = h.bufnr ~= nil and h.bufnr == active
    local number = is_active and ("[%d]"):format(h.number) or (" %d "):format(h.number)
    local before = " "
      .. (" "):rep(number_w - #number)
      .. number
      .. " "
      .. pad(clean(h.name), name_w)
    local state = state_text(h)
    before = before .. "   "
    lines[#lines + 1] = (before .. pad(state, state_w) .. "   " .. detail_of(h)):gsub("%s+$", "")
    rows[#rows + 1] = {
      number = h.number,
      text = lines[#lines],
      state_from = #before,
      state_to = #before + #state,
      group = STATE_GROUPS[bar.state_of(h) or ""] or "TerminalBarNumber",
    }
  end
  if #handles == 0 then
    lines[1] = "  no terminal yet"
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "  1-9 go to   + new   x close   q quit"
  for _, line in ipairs(key_lines()) do
    lines[#lines + 1] = "  " .. line
  end
  return lines, rows
end

---@internal
---@param width integer
---@param height integer
---@return vim.api.keyset.win_config
local function geometry(width, height)
  local w = math.max(1, math.min(width, vim.o.columns - 2))
  local h = math.max(1, math.min(height, vim.o.lines - vim.o.cmdheight - 3))
  return {
    relative = "editor",
    width = w,
    height = h,
    row = math.max(0, math.floor((vim.o.lines - h) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - w) / 2) - 1),
  }
end

---@internal
--- The line a terminal is on.
---@param state Terminal.OverviewState
---@param h Terminal.Handle|nil
---@return integer|nil
local function line_of(state, h)
  for line, other in ipairs(state.rows) do
    if other == h then
      return line
    end
  end
  return nil
end

---@internal
--- Draw it again: what the terminals do goes on while it is open. The cursor stays on its terminal, not
--- on its line; when that one has gone, or it was on none, it is on the blank line below them, so that
--- `x` never means one that moved up.
---@return nil
local function render()
  local state = open
  if not state or not api.nvim_buf_is_valid(state.buf) or not api.nvim_win_is_valid(state.win) then
    return
  end
  local cursor = api.nvim_win_get_cursor(state.win)[1]
  local on = state.rows[cursor]
  local handles = state.host.terminals()
  local origin = api.nvim_win_is_valid(state.origin) and api.nvim_win_get_buf(state.origin) or nil
  local lines, rows = M.lines(handles, origin)
  vim.bo[state.buf].modifiable = true
  api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.bo[state.buf].modifiable = false
  api.nvim_buf_clear_namespace(state.buf, NS, 0, -1)
  state.rows = {}
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, fn.strdisplaywidth(line) + 2)
  end
  for i, row in ipairs(rows) do
    state.rows[i] = handles[i]
    api.nvim_buf_set_extmark(state.buf, NS, i - 1, row.state_from, {
      end_col = row.state_to,
      hl_group = row.group,
    })
  end
  for i = math.max(#rows, 1), #lines - 1 do
    api.nvim_buf_set_extmark(
      state.buf,
      NS,
      i,
      0,
      { end_col = #lines[i + 1], hl_group = "TerminalBarHint" }
    )
  end
  pcall(api.nvim_win_set_config, state.win, geometry(width, #lines))
  if on or cursor <= #rows then
    api.nvim_win_set_cursor(state.win, { line_of(state, on) or #rows + 1, 0 })
  end
end

---@internal
--- Close it, do `action` in the window it came from, and go on typing when that is what was done there.
--- Terminal mode comes last: `action` can lead to a terminal whose job has ended, where a key typed in
--- that mode deletes the buffer.
---@param action? fun(project: Terminal.Project)
---@param stay? boolean Leave the cursor where it is (it went elsewhere already)
---@return nil
local function leave(action, stay)
  local state = open
  if not state then
    return
  end
  open = nil
  bar.on_refresh = nil
  if not stay and api.nvim_win_is_valid(state.origin) then
    pcall(api.nvim_set_current_win, state.origin)
  end
  if api.nvim_win_is_valid(state.win) then
    pcall(api.nvim_win_close, state.win, true)
  end
  if action then
    action(state.host)
  end
  if state.typing and not stay then
    for _, h in ipairs(state.host.terminals()) do
      if h.bufnr == api.nvim_get_current_buf() and not h.exited then
        vim.cmd("startinsert")
      end
    end
  end
end

--- Close it. The cursor goes back to the window it came from, in the mode it had there.
---@return nil
function M.close()
  leave()
end

--- Whether it is on the screen.
---@return boolean
function M.is_open()
  return open ~= nil and api.nvim_win_is_valid(open.win)
end

---@internal
---@param h Terminal.Handle
---@return nil
local function go_to(h)
  leave(function(project)
    project.go(h)
  end)
end

---@internal
--- Go to terminal `number`; one that is not there is said, and the overview stays.
---@param number integer
---@return nil
local function go(number)
  for _, h in ipairs(open and open.host.terminals() or {}) do
    if h.number == number then
      go_to(h)
      return
    end
  end
  require("terminal.notify").warn(("no terminal %d in this project"):format(number))
end

---@internal
--- The terminal the cursor is on.
---@return Terminal.Handle|nil
local function under_cursor()
  return open and open.rows[api.nvim_win_get_cursor(open.win)[1]] or nil
end

---@internal
---@return nil
local function close_one()
  local h = under_cursor()
  local state = open
  if not h or not state then
    return
  end
  local line = api.nvim_win_get_cursor(state.win)[1]
  local neighbour = state.rows[line + 1] or state.rows[line - 1]
  -- The handle, not its name: the cursor is in a buffer without a project here.
  local closed = state.host.close(h)
  local left = #state.host.terminals()
  if left == 0 then
    M.close()
    return
  end
  render()
  -- (the next `x` means the one below it, or above it when the last line went)
  local next_line = closed and line_of(state, neighbour)
  if next_line then
    api.nvim_win_set_cursor(state.win, { next_line, 0 })
  end
end

---@internal
---@param buf integer
---@return nil
local function set_keys(buf)
  ---@param lhs string
  ---@param rhs fun()
  ---@param desc string
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  -- What works in a terminal works here as well: the overview goes, then the key does what it does.
  local keymaps = require("terminal.bindings.keymaps")
  for _, action in ipairs({ "toggle", "next", "prev", "new" }) do
    for _, lhs in ipairs(keymaps.keys_of(action)) do
      map(lhs, function()
        leave(function(project)
          project[action]()
        end)
      end, "Close the overview, then: " .. action)
    end
  end
  for _, lhs in ipairs(keymaps.keys_of("overview")) do
    map(lhs, M.close, "Close the overview")
  end
  for n = 1, 9 do
    map(tostring(n), function()
      go(n)
    end, ("Go to terminal %d"):format(n))
  end
  map("<CR>", function()
    local h = under_cursor()
    if h then
      go_to(h)
    end
  end, "Go to the terminal on this line")
  map("+", function()
    leave(function(project)
      project.new()
    end)
  end, "New terminal")
  map("x", close_one, "Close the terminal on this line")
  map("q", M.close, "Close the overview")
  map("<Esc>", M.close, "Close the overview")
end

--- Open it, or close it when it is open.
---@param host Terminal.Project
---@return boolean ok
---@return string|nil err
function M.toggle(host)
  if open and M.is_open() then
    if open.host.root == host.root then
      M.close()
      return true, nil
    end
    -- (a click in the bar of another project: that one is asked for)
    leave(nil, true)
  end
  open = nil
  local float = require("terminal.config").get("float")
  local origin = api.nvim_get_current_win()
  local typing = api.nvim_get_mode().mode == "t"
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "terminal-overview"
  -- A `:Terminal` command typed in here is about the project it shows.
  vim.b[buf][require("terminal.core.context").BUFFER_VAR] = { root = host.root }
  local framed = float.border ~= "none" and float.border ~= ""
  local config = vim.tbl_extend("force", geometry(20, 3), {
    style = "minimal",
    border = framed and float.border or "rounded",
    zindex = float.zindex + 10,
    -- (on the ground of the float: a title does not get that from Neovim, a border does)
    title = {
      {
        (" Terminals · %s "):format(clean(vim.fs.basename(host.root))),
        { "NormalFloat", "FloatBorder", "TerminalBarName" },
      },
    },
    title_pos = "left",
  })
  local ok, win = pcall(api.nvim_open_win, buf, true, config)
  if not ok then
    pcall(api.nvim_buf_delete, buf, { force = true })
    return false, ("cannot open the overview: %s"):format(tostring(win))
  end
  open = { host = host, win = win, buf = buf, origin = origin, typing = typing, rows = {} }
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false
  set_keys(buf)
  render()
  local shown = api.nvim_win_get_buf(origin)
  api.nvim_win_set_cursor(win, { 1, 0 })
  for line, h in pairs(open.rows) do
    if h.bufnr == shown then
      api.nvim_win_set_cursor(win, { line, 0 })
    end
  end
  bar.on_refresh = render
  -- (closing a terminal can move the cursor for a moment, so it is asked again afterwards)
  api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    callback = function()
      vim.schedule(function()
        if open and open.buf == buf and api.nvim_get_current_win() ~= win then
          leave(nil, true)
        end
      end)
    end,
  })
  return true, nil
end

return M
