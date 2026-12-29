---@module 'terminal.bar'
--- The bar of a terminal window: its name and the numbers of the project's terminals, in the frame of
--- a float (as its title, which is as wide as the frame) and in the winbar of a split, vsplit or tab.
---
--- `refresh` brings every window up to date from the registry; it is cheap and may be called at any
--- time. It also keeps the "new output" mark: a terminal in no window is listened to until it prints
--- for the first time, and shown again it has none.
---
--- A winbar somebody else set on the window stays; the one set here is taken away again when the window
--- shows something else.
---@see terminal.core.bar_text

local api, fn = vim.api, vim.fn
local bar_text = require("terminal.core.bar_text")

local M = {}

--- What Neovim still had to draw when a terminal is left is not new: output within this time does not
--- count. A shell that had not shown anything yet (a restored session) is still drawing its prompt; it
--- gets longer from its first output on.
local GRACE_MS = 100
local PROMPT_GRACE_MS = 500

--- In every winbar of ours, so it is known again.
local MARK = "v:lua.require'terminal.bar'"

--- The argument of a click that is not a number of a terminal (those end at `registry.MAX_NUMBER`).
local CLICK_NEW = 10001
local CLICK_OVERVIEW = 10002

---@type table<string, string>
local GROUPS = {
  TerminalBarName = "Title",
  TerminalBarNumber = "Comment",
  TerminalBarActive = "Title",
  TerminalBarOutput = "DiagnosticWarn",
  TerminalBarExited = "DiagnosticError",
  TerminalBarPane = "Comment",
  TerminalBarHint = "Comment",
}

--- Part of the bar -> highlight group; the strokes take the one of the frame.
---@type table<string, string>
local GROUP_OF = {
  name = "TerminalBarName",
  number = "TerminalBarNumber",
  active = "TerminalBarActive",
  output = "TerminalBarOutput",
  exited = "TerminalBarExited",
  pane = "TerminalBarPane",
  hint = "TerminalBarHint",
}

---@type Terminal.Registry|nil
local registry = nil

--- What can be done with the terminals of a project (the facade's).
---@type (fun(root: string): Terminal.Project)|nil
local project_of = nil

--- Called when a winbar appeared or went: the height of a terminal changed with it. Set by the native
--- backend, which keeps a job from being stopped right after (see `LAYOUT_SETTLE_MS` there).
---@type fun()|nil
M.on_resize = nil

--- Called with every `refresh`: the overview shows the same things while it is open.
---@type fun()|nil
M.on_refresh = nil

---@internal
--- `default`: what a colour scheme or the user says about them wins, and `:highlight clear` brings
--- the links back.
---@return nil
local function set_groups()
  for name, link in pairs(GROUPS) do
    api.nvim_set_hl(0, name, { default = true, link = link })
  end
end

---@internal
---@param handle Terminal.Handle
---@return boolean
local function on_screen(handle)
  return #fn.win_findbuf(handle.bufnr) > 0
end

---@internal
--- Whether a terminal has drawn nothing so far.
---@param bufnr integer
---@return boolean
local function blank(bufnr)
  for _, line in ipairs(api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:find("%S") then
      return false
    end
  end
  return true
end

---@internal
--- Listen until the hidden terminal prints. One listener per terminal; it goes with the first output
--- that counts, or that comes while the terminal is on the screen again.
---@param handle Terminal.Handle
---@return nil
local function watch(handle)
  if not handle.away then
    handle.away = {
      grace = vim.uv.hrtime() + GRACE_MS * 1e6,
      -- (a command has no prompt: whatever it prints is its output)
      blank = not handle.rerun and blank(handle.bufnr),
    }
  end
  if handle.watched then
    return
  end
  handle.watched = api.nvim_buf_attach(handle.bufnr, false, {
    on_lines = function()
      local away = handle.away
      if not away or handle.disposed or handle.exited then
        handle.watched = false
        return true
      end
      if away.blank then
        if not blank(handle.bufnr) then
          away.blank = false
          away.grace = vim.uv.hrtime() + PROMPT_GRACE_MS * 1e6
        end
        return
      end
      if vim.uv.hrtime() < away.grace then
        return
      end
      handle.watched = false
      handle.unseen = true
      M.later()
      return true
    end,
    on_detach = function()
      handle.watched = false
    end,
  })
end

---@internal
--- The state a terminal shows in the bar and the overview.
---@param handle Terminal.Handle
---@return "exited"|"output"|"pane"|nil
function M.state_of(handle)
  if handle.backend ~= "native" then
    return "pane"
  elseif handle.exited then
    return "exited"
  end
  return handle.unseen and "output" or nil
end

---@internal
--- The top line of a float's frame: its character and the highlight groups it is drawn with, the
--- background of the float first (a title does not get that from Neovim, a border does). nil when the
--- frame has none.
---@param win integer
---@param config vim.api.keyset.win_config
---@return string|nil char
---@return (string|integer)[]|nil groups
local function top_line(win, config)
  local border = config.border
  local piece = type(border) == "table" and border[2] or nil
  local char, group = piece, nil
  if type(piece) == "table" then
    char, group = piece[1], piece[2]
  end
  if type(char) ~= "string" or fn.strdisplaywidth(char) ~= 1 then
    return nil, nil
  end
  local mapped = "," .. vim.wo[win].winhighlight
  if not group or group == "" then
    group = mapped:match(",FloatBorder:([^,]+)") or "FloatBorder"
  end
  local ground = mapped:match(",NormalFloat:([^,]+)") or mapped:match(",Normal:([^,]+)")
  return char, { ground or "NormalFloat", group }
end

---@internal
--- What the bar of `handle` consists of in `width` cells.
---@param handle Terminal.Handle
---@param width integer
---@param fill string
---@param clickable boolean
---@return Terminal.BarPart[]
local function parts_for(handle, width, fill, clickable)
  local config = require("terminal.config")
  local cfg = config.get("tabs")
  local tabs = {}
  ---@cast registry -nil (only `refresh` draws, and it does nothing without one)
  for _, h in ipairs(registry:by_number(handle.root)) do
    if not h.disposed then
      tabs[#tabs + 1] = { number = h.number, active = h == handle, state = M.state_of(h) }
    end
  end
  local hints = {}
  if cfg.show_hints then
    -- Something to press or to click: without its key the sign says nothing in a frame.
    local key_of = require("terminal.bindings.keymaps").key_of
    if clickable or key_of("new") then
      hints[#hints + 1] = { text = cfg.symbols.new, kind = "hint", number = CLICK_NEW }
    end
    if clickable or key_of("overview") then
      hints[#hints + 1] = { text = cfg.symbols.overview, kind = "hint", number = CLICK_OVERVIEW }
    end
  end
  if #tabs == 1 and not handle.exited then
    -- A lone number says nothing but that there can be more, so it needs the hints and no brackets.
    tabs = #hints > 0 and { { number = handle.number } } or {}
  end
  local name = cfg.show_name
      and config.get("float").title
      and (handle.rerun and handle.rerun.title or handle.name)
    or nil
  return bar_text.fit({
    width = width,
    fill = fill,
    name = name,
    tabs = tabs,
    hints = hints,
    symbols = cfg.symbols,
  })
end

---@internal
---@param win integer
---@return string
local function winbar_of(win)
  return api.nvim_get_option_value("winbar", { win = win, scope = "local" })
end

--- Whether a winbar is one of ours.
---@param text string
---@return boolean
function M.is_own(text)
  return text:find(MARK, 1, true) ~= nil
end

---@internal
---@param win integer
---@param text string
---@return nil
local function set_winbar(win, text)
  local before = winbar_of(win)
  if before == text or (before ~= "" and not M.is_own(before)) then
    return
  end
  -- (a window of one line has no room for a second: E36)
  local ok = pcall(api.nvim_set_option_value, "winbar", text, { win = win, scope = "local" })
  if ok and (before == "") ~= (text == "") and M.on_resize then
    M.on_resize()
  end
end

---@internal
---@param handle Terminal.Handle
---@param win integer
---@return string
local function winbar_text(handle, win)
  local out = {}
  for _, part in ipairs(parts_for(handle, api.nvim_win_get_width(win), " ", true)) do
    local text = part.text:gsub("%%", "%%%%")
    local group = GROUP_OF[part.kind]
    if group then
      text = ("%%#%s#%s%%*"):format(group, text)
    end
    if part.number then
      text = ("%%%d@%s.click@%s%%X"):format(part.number, MARK, text)
    end
    out[#out + 1] = text
  end
  -- (an own winbar is known by the mark, also one without anything to click)
  return ("%%0@%s.click@%%X"):format(MARK) .. table.concat(out)
end

---@internal
--- Put the plain title back into a frame that had the bar.
---@param handle Terminal.Handle
---@param win integer
---@return nil
local function plain_title(handle, win)
  if not vim.w[win].terminal_nvim_bar then
    return
  end
  vim.w[win].terminal_nvim_bar = nil
  local float = require("terminal.config").get("float")
  local name = handle.rerun and handle.rerun.title or handle.name
  pcall(api.nvim_win_set_config, win, {
    title = float.title and (" %s "):format(name) or "",
    title_pos = float.title_pos,
  })
end

---@internal
---@param handle Terminal.Handle
---@param win integer
---@return nil
local function draw(handle, win)
  local cfg = require("terminal.config").get("tabs")
  local config = api.nvim_win_get_config(win)
  local floating = config.relative ~= ""
  local wanted = cfg.enable
  if floating then
    wanted = wanted and cfg.float
  else
    wanted = wanted and cfg.winbar
  end
  local char, groups
  if floating then
    char, groups = top_line(win, config)
  end
  if char and wanted then
    local title = {}
    for _, part in ipairs(parts_for(handle, api.nvim_win_get_width(win), char, false)) do
      local stack = vim.list_extend({}, groups or {})
      stack[#stack + 1] = GROUP_OF[part.kind]
      title[#title + 1] = { part.text, stack }
    end
    vim.w[win].terminal_nvim_bar = true
    pcall(api.nvim_win_set_config, win, { title = title, title_pos = "left" })
  elseif char then
    plain_title(handle, win)
  end
  set_winbar(win, wanted and not char and winbar_text(handle, win) or "")
end

--- Bring the bars up to date, and note which terminals are on the screen.
---@return nil
function M.refresh()
  if not registry then
    return
  end
  for _, handle in ipairs(registry:list()) do
    local bufnr = handle.bufnr
    if handle.backend == "native" and bufnr and api.nvim_buf_is_valid(bufnr) then
      if on_screen(handle) then
        handle.unseen, handle.away = nil, nil
      elseif not handle.unseen and not handle.exited and not handle.disposed then
        watch(handle)
      end
    end
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    local handle = registry:find_by_buf(api.nvim_win_get_buf(win))
    if handle and handle.backend == "native" then
      draw(handle, win)
    elseif M.is_own(winbar_of(win)) then
      -- (Neovim drops a local winbar with the buffer; a session file with 'localoptions' brings it back)
      set_winbar(win, "")
    end
  end
  if M.on_refresh then
    M.on_refresh()
  end
end

local queued = false

--- `refresh` once the current event is over, however often it is asked for.
---@return nil
function M.later()
  if queued then
    return
  end
  queued = true
  vim.schedule(function()
    queued = false
    M.refresh()
  end)
end

--- A click into the winbar (`%@` in 'statusline').
---@param what integer The number of a terminal, CLICK_NEW or CLICK_OVERVIEW
---@param _clicks integer
---@param button string
---@return nil
function M.click(what, _clicks, button)
  if button ~= "l" or what < 1 then
    return
  end
  local win = fn.getmousepos().winid
  local shown = registry
    and api.nvim_win_is_valid(win)
    and registry:find_by_buf(api.nvim_win_get_buf(win))
  if not shown or not project_of then
    return
  end
  -- What was clicked is settled now: by the time it is done the window can show something else, and the
  -- project must not be the one of the working directory then.
  local project = project_of(shown.root)
  ---@cast registry -nil (without one nothing is `shown`)
  local target = what < CLICK_NEW and registry:find_number(shown.root, what) or nil
  -- (after the click: Neovim is still handling the mouse)
  vim.schedule(function()
    if not api.nvim_win_is_valid(win) or not pcall(api.nvim_set_current_win, win) then
      require("terminal.notify").warn("cannot go to the window that was clicked")
      return
    end
    if what == CLICK_NEW then
      project.new()
    elseif what == CLICK_OVERVIEW then
      project.overview()
    elseif target then
      project.go(target)
    else
      require("terminal.notify").warn(("no terminal %d in this project"):format(what))
    end
  end)
end

--- Follow the terminals of `terminals`. Called by every `setup()`: it replaces what the one before set.
---@param terminals Terminal.Registry
---@param project fun(root: string): Terminal.Project
---@return nil
function M.setup(terminals, project)
  registry = terminals
  project_of = project
  terminals.on_change = M.later
  set_groups()
  local Autocmd = require("lib.nvim.bindings.autocmd")
  local group = Autocmd.group("terminal.bar", true)
  Autocmd.create(
    { "BufWinEnter", "BufWinLeave", "WinClosed", "WinResized", "VimResized" },
    M.later,
    {
      group = group,
      desc = "terminal.nvim: bring the bars of the terminal windows up to date",
    }
  )
  M.refresh()
end

return M
