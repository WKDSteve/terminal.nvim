---@module 'terminal.backends.native'
--- The `native` backend: terminals are Neovim `:terminal` buffers in a float, split, vsplit or
--- tab. Always available; every other backend falls back to it.
---
--- `new(registry)` returns a backend whose handles live in the given registry. The one thing
--- that is not per backend is the `BufWipeout` watcher: it is a named autocommand group, so it
--- is bound to the registry of the backend created last.

local bar = require("terminal.bar")
local context = require("terminal.core.context")
local layout_math = require("terminal.core.layout")
local registry_mod = require("terminal.core.registry")

local api = vim.api
local fn = vim.fn

--- How long `close` waits for a stopped job to report its exit: a shell reacts to the signal in
--- milliseconds, one that does not within a second is stuck.
local JOB_STOP_WAIT_MS = 1000

--- How long `close` keeps waiting for the process itself after that warning. Neovim ends a job
--- that ignores its stop signal on its own after a few seconds, and `jobwait` ignores its timeout
--- once `jobstop` was called, so this is an upper bound that is not expected to be reached.
local JOB_KILL_WAIT_MS = 5000

--- Windows only: how long a layout change (a window of this backend opened or closed) has to be in
--- the past before a job is stopped. Closing one terminal's window resizes its neighbours' ConPTYs,
--- and stopping the job of such a terminal within a few milliseconds kills Neovim (0xC0000005:
--- `close(a); close(b)` on two running splits, every time; 30 ms apart it never happened). Measured
--- steps: 10 ms crashed, 20 ms 3 of 4 survived, 30..150 ms 3 of 3. 100 ms keeps clear of it on a
--- loaded machine.
local LAYOUT_SETTLE_MS = 100

local M = {}

---@internal
---Whether a terminal job is started by forking this editor (forkpty on Linux and macOS); ConPTY on Windows
---starts the program itself. A field so a spec can take the other branch.
M.forks = fn.has("win32") == 0

--- How long after its start a terminal job that has drawn nothing may still be this editor's fork before its `exec`.
--- The fork execs within milliseconds; a second keeps clear of a loaded machine.
local FORK_WINDOW_MS = 1000

---@internal
---Whether the job of `handle` may still be this editor's fork before its `exec`: started by forking (Linux, macOS)
---less than FORK_WINDOW_MS ago, and its terminal has shown nothing yet. Such a fork still runs this editor's libuv
---signal handlers: the SIGHUP that `jobstop` causes (it closes the pty master) is written into THIS editor's signal
---pipe, and the editor dies of "Caught deadly signal 'SIGHUP'" (terminal.nvim's specs on macOS; the same race is
---described in testing.nvim@29ceecd). Not asked of the process table: `nvim_get_proc` runs `ps` there.
---@param handle { started_ns?: integer, bufnr?: integer }
---@return boolean
function M.may_be_unexeced_fork(handle)
  if not M.forks or type(handle.started_ns) ~= "number" then
    return false
  end
  if (vim.uv.hrtime() - handle.started_ns) / 1e6 >= FORK_WINDOW_MS then
    return false
  end
  local bufnr = handle.bufnr
  if bufnr and api.nvim_buf_is_valid(bufnr) then
    for _, line in ipairs(api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
      if line ~= "" then
        return false
      end
    end
  end
  return true
end

---@internal
--- The buffer a window shows after its terminal is gone: the one `:bdelete` would show -- the
--- alternate buffer, else the most recently used listed one -- and a fresh empty buffer only when
--- the editor has no other.
---@param exclude integer The terminal buffer that is going away
---@param win integer The window that shows it (its alternate buffer counts, not the current window's)
---@return integer bufnr
---@return boolean created True when the buffer is a new empty one (the caller owns it)
local function replacement(exclude, win)
  local function usable(b)
    return b > 0 and b ~= exclude and api.nvim_buf_is_valid(b) and vim.bo[b].buflisted
  end
  local alt = api.nvim_win_call(win, function()
    return fn.bufnr("#")
  end)
  if usable(alt) then
    return alt, false
  end
  local listed = fn.getbufinfo({ buflisted = 1 })
  table.sort(listed, function(a, b)
    return a.lastused > b.lastused
  end)
  for _, info in ipairs(listed) do
    if usable(info.bufnr) then
      return info.bufnr, false
    end
  end
  return api.nvim_create_buf(true, false), true
end

---@internal
--- How many normal (not floating) windows a tab page has.
---@param tab integer
---@return integer
local function normal_windows(tab)
  return #vim.tbl_filter(function(w)
    return api.nvim_win_get_config(w).relative == ""
  end, api.nvim_tabpage_list_wins(tab))
end

---@internal
--- Whether closing `win` is not possible because it is the last normal window of the last tab
--- (`true`: it has to show another buffer instead). A floating window is never that: floats are not
--- "windows left to look at". `leave_window` acts on this answer, `replaced_windows` asks it ahead of
--- time.
---@param win integer
---@param normal_left integer Normal windows in the window's tab right now
---@param tabs_left integer Tab pages right now
---@return boolean replaced
local function is_replaced(win, normal_left, tabs_left)
  if api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  return normal_left <= 1 and tabs_left <= 1
end

---@internal
--- The windows of the terminal buffer that closing will not close but give another buffer, worked
--- out in the order they are taken (closing one window can make the next one the last). At most one:
--- the last normal window of the last tab.
---@param bufnr integer
---@return integer[] wins
local function replaced_windows(bufnr)
  local out = {}
  local left = {}
  local tabs = #api.nvim_list_tabpages()
  for _, win in ipairs(fn.win_findbuf(bufnr)) do
    if api.nvim_win_get_config(win).relative == "" then
      local tab = api.nvim_win_get_tabpage(win)
      left[tab] = left[tab] or normal_windows(tab)
      if is_replaced(win, left[tab], tabs) then
        out[#out + 1] = win
      else
        left[tab] = left[tab] - 1
        if left[tab] == 0 then
          tabs = tabs - 1
        end
      end
    end
  end
  return out
end

---@internal
--- `nvim_win_close` that answers instead of raising.
---@param win integer
---@return boolean ok
---@return string|nil err
local function try_close(win)
  local ok, err = pcall(api.nvim_win_close, win, true)
  if ok then
    return true, nil
  end
  return false, tostring(err)
end

---@internal
--- The body of `close_window`; it may raise, `close_window` answers for it.
---@param win integer
---@param bufnr integer
---@return boolean ok
---@return string|nil err
local function leave_window(win, bufnr)
  if not api.nvim_win_is_valid(win) then
    return true, nil
  end
  local normal_left = normal_windows(api.nvim_win_get_tabpage(win))
  if not is_replaced(win, normal_left, #api.nvim_list_tabpages()) then
    return try_close(win)
  end
  local repl, created = replacement(bufnr, win)
  local shown, serr = pcall(api.nvim_win_set_buf, win, repl)
  if not shown then
    -- 'winfixbuf' (E1513) or a locked window: the empty buffer made for it must not stay behind.
    if created then
      pcall(api.nvim_buf_delete, repl, { force = true })
    end
    return false, tostring(serr)
  end
  return true, nil
end

---@internal
--- Close one window without ever closing the last window of the editor. Floating windows are not
--- "windows left to look at": with the terminal in the only normal window and a float open,
--- closing it would raise E444, so that case shows another buffer instead.
---
--- Answers instead of raising: Neovim refuses to close or change a window in places the plugin
--- does not control (textlock inside an `<expr>` mapping, the command-line window, a window with
--- 'winfixbuf'), and `hide`/`close` must tell the caller about that.
---@param win integer
---@param bufnr integer The terminal buffer the window shows (it is not a valid replacement)
---@return boolean ok False when the window still shows the terminal
---@return string|nil err Neovim's reason
local function close_window(win, bufnr)
  local ok, res, err = pcall(leave_window, win, bufnr)
  if not ok then
    return false, tostring(res)
  end
  return res, err
end

---@internal
--- The configuration of a float for `nvim_open_win`.
---@param float table The `float` settings that apply
---@param title string What the title says, when there is one
---@return vim.api.keyset.win_config
local function float_window(float, title)
  local geo = layout_math.float(vim.o.columns, vim.o.lines, float)
  local config = {
    relative = "editor",
    row = geo.row,
    col = geo.col,
    width = geo.width,
    height = geo.height,
    style = "minimal",
    border = float.border,
    zindex = float.zindex,
  }
  if float.title and float.border and float.border ~= "none" and float.border ~= "" then
    config.title = (" %s "):format(title)
    config.title_pos = float.title_pos
  end
  return config
end

---@internal
--- The `float` settings of a terminal: the configured ones with what its `run` with `direct` overrides.
---@param handle Terminal.Handle|nil
---@return table
local function float_of(handle)
  local float = require("terminal.config").get("float")
  local own = handle and handle.rerun and handle.rerun.float
  return own and vim.tbl_extend("force", float, own) or float
end

--- Bring the title of a terminal's floating windows in line with its name.
---@param handle Terminal.Handle
---@return nil
function M.retitle(handle)
  for _, win in ipairs(handle.bufnr and fn.win_findbuf(handle.bufnr) or {}) do
    if api.nvim_win_get_config(win).relative ~= "" then
      local frame = float_window(float_of(handle), handle.name)
      if frame.title then
        pcall(api.nvim_win_set_config, win, { title = frame.title, title_pos = frame.title_pos })
      end
    end
  end
end

---@internal
--- The window among `wins` a person means: the current one, else one of this tab page, else the first.
---@param wins integer[] Not empty
---@return integer
local function nearest_window(wins)
  local here = api.nvim_get_current_win()
  local tab = api.nvim_get_current_tabpage()
  local found
  for _, win in ipairs(wins) do
    if win == here then
      return win
    elseif not found and api.nvim_win_get_tabpage(win) == tab then
      found = win
    end
  end
  return found or wins[1]
end

---@internal
--- Terminal mode for a terminal that was just brought into its window: on when `start_insert` asks for
--- it and it is off, never for one whose job has ended (a key typed there deletes the buffer).
---@param handle Terminal.Handle
---@param start_insert boolean|nil
---@return nil
local function settle_mode(handle, start_insert)
  if api.nvim_get_current_buf() ~= handle.bufnr then
    return
  end
  local on = api.nvim_get_mode().mode == "t"
  if handle.exited then
    if on then
      vim.cmd("stopinsert")
    end
  elseif start_insert and not on then
    vim.cmd("startinsert")
  end
end

local ON_KEY = api.nvim_create_namespace("terminal.native.keep_mode")

---@internal
--- Go on in terminal mode when the buffer of a terminal is deleted; called right before that. Before 0.11.6 Neovim leaves that mode
--- when the terminal it was typing in is deleted by an event (`on_exit` is one), also when the window
--- shows another terminal by then; a `startinsert` given before that is dropped. So it is given after the
--- mode was left. The next key ends the wait: what leaves the mode from then on is the user.
---@return nil
local function keep_terminal_mode()
  local buf = api.nvim_get_current_buf()
  if
    fn.has("nvim-0.11.6") == 1
    or vim.bo[buf].buftype ~= "terminal"
    or api.nvim_get_mode().mode ~= "t"
  then
    return
  end
  local win = api.nvim_get_current_win()
  local group = api.nvim_create_augroup("terminal.native.keep_mode", { clear = true })
  local function done()
    vim.on_key(nil, ON_KEY)
    api.nvim_clear_autocmds({ group = group })
  end
  vim.on_key(done, ON_KEY)
  api.nvim_create_autocmd("TermLeave", {
    group = group,
    desc = "terminal.nvim: terminal mode goes on after a terminal ended (Neovim before 0.11.6)",
    callback = function()
      done()
      vim.schedule(function()
        -- (the user can be elsewhere by now, or this one has ended as well: a key would delete it)
        if
          api.nvim_get_current_win() == win
          and api.nvim_get_current_buf() == buf
          and api.nvim_get_mode().mode == "nt"
          and fn.jobwait({ vim.bo[buf].channel }, 0)[1] == -1
        then
          vim.cmd("startinsert")
        end
      end)
    end,
  })
end

---@internal
--- Open a window for `bufnr` according to `spec.layout`; the window becomes the current one.
---@param bufnr integer
---@param spec Terminal.SpawnSpec
---@return integer|nil win
---@return string|nil err
local function open_window(bufnr, spec)
  local layout = spec.layout
  if layout == "float" then
    local float = spec.float or {}
    local ok, win =
      pcall(api.nvim_open_win, bufnr, true, float_window(float, spec.title or spec.name))
    if not ok then
      return nil, tostring(win)
    end
    if float.winblend then
      vim.wo[win].winblend = float.winblend
    end
    return win, nil
  elseif layout == "split" or layout == "vsplit" then
    ---@cast layout "split"|"vsplit"
    local size = layout_math.split(layout, vim.o.columns, vim.o.lines, (spec.split or {}).size)
    local config = layout == "split" and { split = "below", win = -1, height = size }
      or { split = "right", win = -1, width = size }
    local ok, win = pcall(api.nvim_open_win, bufnr, true, config)
    if not ok then
      return nil, tostring(win)
    end
    return win, nil
  elseif layout == "tab" then
    -- (a text lock or the command-line window refuses this like any other window)
    local ok, terr = pcall(function()
      vim.cmd("$tabnew")
    end)
    if not ok then
      return nil, tostring(terr)
    end
    local win = api.nvim_get_current_win()
    local placeholder = api.nvim_win_get_buf(win)
    api.nvim_win_set_buf(win, bufnr)
    if
      placeholder ~= bufnr
      and api.nvim_buf_is_valid(placeholder)
      and api.nvim_buf_get_name(placeholder) == ""
      and not vim.bo[placeholder].modified
    then
      pcall(api.nvim_buf_delete, placeholder, { force = true })
    end
    return win, nil
  end
  return nil, ("unknown layout '%s'"):format(tostring(layout))
end

--- Create the native backend.
---@param registry Terminal.Registry Where this backend's handles are kept
---@return Terminal.Backend
function M.new(registry)
  -- Filled by the `function backend.<name>` definitions below; `new` returns it as a
  -- `Terminal.Backend`, which is where the language server checks that nothing is missing.
  local backend = {
    name = "native",
  }

  ---@internal
  --- Remove `handle` from the registry -- but only if the registry still holds *this* handle. A
  --- terminal that was replaced under the same id (close + spawn in one tick) must not take its
  --- successor with it when its deferred exit handler or BufWipeout fires late.
  ---@param handle Terminal.Handle
  local function forget(handle)
    if registry:get(handle.id) == handle then
      registry:remove(handle.id)
    end
  end

  -- When a terminal buffer goes away by any other route (`:bwipeout`, a plugin), forget its handle.
  -- One autocommand for all terminals in a named group instead of one per buffer; a backend that
  -- is created again (a second `setup()`) replaces the group instead of doubling the handler.
  local Autocmd = require("lib.nvim.bindings.autocmd")
  Autocmd.create("BufWipeout", function(args)
    local h = registry:find_by_buf(args.buf)
    if h and h.backend == "native" then
      forget(h)
    end
  end, {
    group = Autocmd.group("terminal.native", true),
    desc = "terminal.nvim: forget a wiped terminal buffer",
  })

  -- The terminal that has the focus is the one that was used last: `toggle` outside of a terminal
  -- comes back to it. Any way into the window counts (a key, the mouse, `:buffer`).
  Autocmd.create({ "BufEnter", "WinEnter" }, function()
    local h = registry:find_by_buf(api.nvim_get_current_buf())
    if h then
      registry:touch(h)
    end
  end, {
    group = Autocmd.group("terminal.native"),
    desc = "terminal.nvim: note which terminal was used last",
  })

  -- When this backend last opened or closed a window (`vim.uv.hrtime()`, ns); see `settle_layout`.
  local layout_changed_at = 0

  ---@internal
  --- Note that a window was just opened or closed.
  local function layout_changed()
    layout_changed_at = vim.uv.hrtime()
  end

  -- A winbar takes a line from the terminal below it: the same for its ConPTY.
  bar.on_resize = layout_changed

  -- Any window counts, not only this backend's own: the window of an `adopt` view or of another
  -- plugin resizes the ConPTY of a running terminal just the same.
  Autocmd.create({ "WinNew", "WinClosed" }, layout_changed, {
    group = Autocmd.group("terminal.native"),
    desc = "terminal.nvim: note a layout change before a job is stopped (Windows)",
  })

  ---@internal
  --- Windows only: let the last layout change be `LAYOUT_SETTLE_MS` old before a job is stopped (see
  --- there). Elsewhere, and when nothing changed lately, it returns at once.
  local function settle_layout()
    if not require("lib.nvim.cross.platform.is_windows")() then
      return
    end
    local left = LAYOUT_SETTLE_MS - (vim.uv.hrtime() - layout_changed_at) / 1e6
    if left > 0 then
      -- (a pause that cannot be had must not abort the close: `close` has marked the handle
      -- disposed by now and the job would be left running)
      pcall(vim.wait, math.ceil(left))
    end
  end

  -- A scratch buffer that could not be deleted (see `editing_blocked`); kept so the next probe
  -- reuses it instead of leaving another one behind (one at most, until the lock is gone).
  local probe_buf = nil

  ---@internal
  --- Why Neovim refuses, right now, to close windows or delete buffers; nil when it does not. It
  --- refuses both under a text lock (an `<expr>` mapping, E565) and in the command-line window
  --- (E11), and the only way to know is to ask with a buffer nobody cares about: a terminal must
  --- not be stopped first and found undeletable afterwards. The probe runs with every event ignored: a
  --- `BufNew` handler of the user that fails for a scratch buffer must not read as a refusal, and
  --- none of them should see a buffer that is made and gone within a call. When the question
  --- cannot be asked at all the answer is "no obstacle known": the real operation then answers.
  ---@return string|nil reason Neovim's own words
  local function editing_blocked()
    -- No autocommand may see the probe buffer: 'eventignore' is what `:noautocmd` sets, and unlike
    -- parsing the output of an `:echo` (empty on Neovim 0.11 inside the command-line window, which
    -- left the question unasked and the job stopped before the refusal came) it works the same on every version.
    -- (An `OptionSet` handler for 'eventignore' itself does run, twice; `:noautocmd set` cannot be
    -- used instead: it puts 'eventignore' back right after the command.)
    local saved = vim.o.eventignore
    vim.o.eventignore = "all"
    local blocked
    if not (probe_buf and api.nvim_buf_is_valid(probe_buf)) then
      local made, buf = pcall(api.nvim_create_buf, false, true)
      if made and buf and buf > 0 then
        probe_buf = buf
      else
        probe_buf = nil
      end
    end
    if probe_buf then
      local deleted, err = pcall(api.nvim_buf_delete, probe_buf, { force = true })
      if deleted then
        probe_buf = nil
      else
        -- "E565: Not allowed to change text or change window": keep the code and its words
        blocked = tostring(err):match(".*(E%d+: .*)$") or tostring(err)
      end
    end
    vim.o.eventignore = saved
    return blocked
  end

  ---@internal
  --- Whether taking the terminal's windows away (and its buffer after them) would be refused, found
  --- out BEFORE anything is stopped or changed: a refusal that only shows afterwards leaves a dead
  --- job in a window that stays, an empty buffer nobody asked for, or a terminal that is gone from the
  --- screen but not from the registry. Three things refuse: a text lock or the command-line window
  --- (see `editing_blocked`) and a window with 'winfixbuf' that would have to show another buffer.
  ---@param handle Terminal.Handle
  ---@param windows_only? boolean `hide` leaves the buffer alone: a hidden terminal has nothing to ask
  ---@return string|nil reason Ready to be returned to the caller
  local function closing_refusal(handle, windows_only)
    local bufnr = handle.bufnr
    if not bufnr or not api.nvim_buf_is_valid(bufnr) then
      return nil
    end
    local shown = #fn.win_findbuf(bufnr) > 0
    if windows_only and not shown then
      return nil
    end
    local blocked = editing_blocked()
    if blocked then
      return ("%s: %s"):format(
        shown and "cannot close the window" or "cannot delete the buffer",
        blocked
      )
    end
    for _, win in ipairs(replaced_windows(bufnr)) do
      if vim.wo[win].winfixbuf then
        return "cannot close the window: E1513: Cannot switch buffer. 'winfixbuf' is enabled"
      end
    end
    return nil
  end

  ---@internal
  --- Show `handle` in `win` in place of the terminal that is there: the window stays, nothing is
  --- opened or closed. Neovim hands window options from a buffer's last window to its next one, so what
  --- belongs to this window ('winblend', a winbar) is put back and the configured options are set again. A float
  --- takes the title of the terminal, and its size when that is not the one of the terminal before
  --- (`run` with `float`); otherwise it stays where the user may have moved it.
  ---
  --- Answers instead of raising: a text lock, the command-line window and 'winfixbuf' refuse this.
  ---@param win integer
  ---@param handle Terminal.Handle
  ---@return boolean ok
  ---@return string|nil err
  local function put_in_window(win, handle)
    local before = registry:find_by_buf(api.nvim_win_get_buf(win))
    local blend = vim.wo[win].winblend
    local winbar = api.nvim_get_option_value("winbar", { win = win, scope = "local" })
    local used = handle.used
    local ok, err = pcall(api.nvim_win_set_buf, win, handle.bufnr)
    if not ok then
      return false, ("cannot switch in this window: %s"):format(tostring(err))
    end
    -- The size of a ConPTY can change with it: the next `close` keeps its distance.
    layout_changed()
    if win ~= api.nvim_get_current_win() then
      handle.used = used -- (it was not used, it is only shown)
    end
    vim.w[win].terminal_nvim_switched = true
    pcall(api.nvim_set_option_value, "winbar", winbar, { win = win, scope = "local" })
    api.nvim_win_call(win, function()
      require("terminal.core.window_options").set(require("terminal.config").get("window_options"))
    end)
    if api.nvim_win_get_config(win).relative == "" then
      handle.layout = before and before.layout ~= "float" and before.layout or "split"
      return true, nil
    end
    handle.layout = "float"
    local float = float_of(handle)
    local frame = float_window(float, handle.rerun and handle.rerun.title or handle.name)
    ---@type vim.api.keyset.win_config|nil
    local wanted = frame
    if vim.deep_equal(float, float_of(before)) then
      vim.wo[win].winblend = blend
      wanted = frame.title and { title = frame.title, title_pos = frame.title_pos } or nil
    else
      vim.wo[win].winblend = float.winblend or 0
    end
    if wanted then
      pcall(api.nvim_win_set_config, win, wanted)
    end
    return true, nil
  end

  ---@internal
  --- The terminal that takes the place of `handle` when it is closed: of the same project, the one
  --- that was used last, and not one that is on the screen already (`handle` itself is). A pane has no
  --- buffer and no place in a window.
  ---@param handle Terminal.Handle
  ---@return Terminal.Handle|nil
  local function successor(handle)
    for _, h in ipairs(registry:by_use(handle.root)) do
      if
        not h.disposed
        and not h.handed_over -- (it has ended itself, and is about to be removed)
        and h.bufnr
        and api.nvim_buf_is_valid(h.bufnr)
        and #fn.win_findbuf(h.bufnr) == 0
      then
        return h
      end
    end
    return nil
  end

  ---@internal
  --- Give the window of a terminal that ends to its successor. Called when its job has ENDED: the
  --- window must not change before that (see `backend.close`). A hidden terminal has no window to give,
  --- and what cannot be switched ('winfixbuf') is closed like before.
  ---@param handle Terminal.Handle
  ---@return nil
  local function hand_over(handle)
    local bufnr = handle.bufnr
    local wins = bufnr and api.nvim_buf_is_valid(bufnr) and fn.win_findbuf(bufnr) or {}
    local heir = #wins > 0 and successor(handle)
    if not heir then
      return
    end
    if put_in_window(nearest_window(wins), heir) then
      bar.refresh()
      -- (nobody asked for this terminal: the mode stays the one the user is in)
      settle_mode(heir, false)
    end
  end

  ---@internal
  --- Whether the terminal has a window of its own: a `run` with `direct` that opened one, and nobody
  --- switched in it. Its command coming to an end closes that window, as it always did; it did not
  --- take the place of another terminal, so none comes back.
  ---@param handle Terminal.Handle
  ---@return boolean
  local function in_own_window(handle)
    if not handle.rerun then
      return false
    end
    for _, win in ipairs(fn.win_findbuf(handle.bufnr)) do
      if vim.w[win].terminal_nvim_switched then
        return false
      end
    end
    return true
  end

  ---@internal
  --- Keep a terminal that stays after its end (`close = "never"`, a failed one with `close_on_success`) out
  --- of terminal mode: there Neovim deletes the buffer, and the output with it, at the next key. The mode is
  --- left when it is on, and again whenever it is switched on in there (`i`, a `startinsert`) or somebody
  --- comes in with it from another terminal.
  ---@param handle Terminal.Handle
  ---@return nil
  local function keep_output(handle)
    api.nvim_create_autocmd({ "TermEnter", "BufEnter" }, {
      buffer = handle.bufnr,
      group = api.nvim_create_augroup("terminal.native.exit", { clear = false }),
      desc = "terminal.nvim: no terminal mode in a terminal that has ended, a key would delete it",
      callback = function()
        -- (insert mode of a file whose window a script leaves for a moment is not ours to end)
        if api.nvim_get_mode().mode == "t" then
          vim.cmd("stopinsert")
        end
      end,
    })
    if api.nvim_get_current_buf() == handle.bufnr then
      vim.cmd("stopinsert")
    end
  end

  ---@internal
  --- What cannot wait for `on_exit`, which comes a moment after `TermClose`: a key that Neovim gets in
  --- between while it is still in the ended terminal deletes the buffer. One that stays is kept out of
  --- terminal mode (`keep_output`). One that goes gives its window away at once when somebody types in it,
  --- so the key goes to the successor. The rest is left to `on_exit`; without a successor, or outside of
  --- terminal mode, so is all of it.
  ---@param handle Terminal.Handle
  ---@param closes fun(code: integer): boolean Whether `on_exit` removes the terminal
  ---@return nil
  local function act_at_end(handle, closes)
    api.nvim_create_autocmd("TermClose", {
      buffer = handle.bufnr,
      group = api.nvim_create_augroup("terminal.native.exit", { clear = false }),
      nested = true,
      desc = "terminal.nvim: the next key does not delete the terminal that ended",
      callback = function()
        -- (Neovim's own annotation says boolean; it is the exit code, see |TermClose|)
        local status = vim.v.event.status --[[@as integer]]
        if handle.disposed then
          return
        elseif not closes(status) then
          keep_output(handle)
        elseif
          api.nvim_get_current_buf() == handle.bufnr
          and api.nvim_get_mode().mode == "t"
          and not in_own_window(handle)
        then
          hand_over(handle)
          handle.handed_over = true
        end
      end,
    })
  end

  ---@internal
  --- Close every window that shows the terminal. Answers instead of raising: Neovim refuses in
  --- places the plugin does not control (textlock, the command-line window, 'winfixbuf').
  ---@param handle Terminal.Handle
  ---@return boolean ok
  ---@return string|nil err
  local function close_windows(handle)
    local bufnr = handle.bufnr
    if not bufnr or not api.nvim_buf_is_valid(bufnr) then
      return true, nil
    end
    for _, win in ipairs(fn.win_findbuf(bufnr)) do
      local ok, err = close_window(win, bufnr)
      if not ok then
        return false, ("cannot close the window: %s"):format(err)
      end
      layout_changed()
    end
    return true, nil
  end

  ---@internal
  --- Delete the terminal's buffer and forget the handle -- in that order, and only when the buffer
  --- is really gone: a buffer that cannot be deleted (textlock) must stay reachable.
  ---@param handle Terminal.Handle
  ---@return boolean ok
  ---@return string|nil err
  local function remove_buffer(handle)
    local bufnr = handle.bufnr
    if bufnr and api.nvim_buf_is_valid(bufnr) then
      keep_terminal_mode()
      local deleted, derr = pcall(api.nvim_buf_delete, bufnr, { force = true })
      if not deleted and api.nvim_buf_is_valid(bufnr) then
        return false, ("cannot delete the buffer: %s"):format(tostring(derr))
      end
    end
    forget(handle)
    return true, nil
  end

  ---@internal
  --- Remove a terminal that has no running job: its window(s) first, then the buffer. When a
  --- window cannot be closed the terminal stays as it is -- registered, buffer alive -- so that it
  --- is still reachable and `close` can be tried again; nothing is left behind that the registry
  --- does not know about.
  ---@param handle Terminal.Handle
  ---@param handed_over? boolean Its window went to another one already: what still shows it is closed
  ---@return boolean ok
  ---@return string|nil err
  local function dispose(handle, handed_over)
    local refusal = closing_refusal(handle)
    if refusal then
      return false, refusal
    end
    -- Set first: from here on the exit of the job must not run the `on_exit` mode.
    handle.disposed = true
    if not handed_over and api.nvim_buf_is_valid(handle.bufnr) and not in_own_window(handle) then
      hand_over(handle)
    end
    local ok, err = close_windows(handle)
    if not ok then
      handle.disposed = nil
      return false, err
    end
    ok, err = remove_buffer(handle)
    if not ok then
      handle.disposed = nil
      return false, err
    end
    return true, nil
  end

  --- Interface method (`Terminal.Backend`); native is always available, so the facade never asks.
  ---@param _env table<string, string|nil>
  ---@return boolean available
  ---@return string|nil reason
  function backend.available(_env)
    return true, nil
  end

  ---@param spec Terminal.SpawnSpec
  ---@return Terminal.Handle|nil handle
  ---@return string|nil err
  function backend.spawn(spec)
    local bufnr = api.nvim_create_buf(false, false)
    -- Closing the window (`hide`) must leave the buffer, and the job in it, alive.
    vim.bo[bufnr].bufhidden = "hide"
    vim.b[bufnr][context.BUFFER_VAR] = { root = spec.root or spec.cwd }

    local root = spec.root or spec.cwd
    ---@type Terminal.Handle
    local handle = {
      id = registry_mod.make_id(root, spec.name),
      name = spec.name,
      number = spec.number,
      root = root,
      backend = "native",
      bufnr = bufnr,
      layout = spec.layout,
      cmd = spec.cmd,
      cwd = spec.cwd,
      session = spec.session,
      rerun = spec.rerun,
    }

    local win = spec.window
    local werr
    local before = win and registry:find_by_buf(api.nvim_win_get_buf(win))
    if win then
      local switched
      switched, werr = put_in_window(win, handle)
      win = switched and win or nil
    else
      win, werr = open_window(bufnr, spec)
    end
    if not win then
      if not pcall(api.nvim_buf_delete, bufnr, { force = true }) then
        -- What refused the window (a text lock) refuses this as well: once it is over.
        vim.schedule(function()
          pcall(api.nvim_buf_delete, bufnr, { force = true })
        end)
      end
      return nil, werr
    end
    layout_changed()

    local cmd = spec.cmd
    if cmd == nil or cmd == "" then
      cmd = vim.o.shell
    end
    -- Native terminals are Neovim's children: they also get the ask bridge's $NVIM_ASK (the
    -- multiplexer backends refuse `env`, so it is added here, not in the shared spec). The user's
    -- own `env` wins.
    local ask_env = require("terminal.ask").env(require("terminal.config").get("ask"))
    local env = spec.env
    if next(ask_env) ~= nil then
      env = vim.tbl_extend("force", ask_env, spec.env or {})
    end
    if env and next(env) == nil then
      env = nil -- `jobstart` refuses an empty Lua table here (E475: it reads as a list)
    end
    ---@param code integer
    ---@return boolean
    local function closes(code)
      local mode = spec.on_exit or "close"
      return mode == "close" or (mode == "close_on_success" and code == 0)
    end
    local job_opts = {
      cwd = spec.cwd,
      env = env,
      on_exit = function(_, code)
        vim.schedule(function()
          handle.exited = true
          handle.exit_code = code
          local handed_over = handle.handed_over
          handle.handed_over = nil
          bar.later()
          if spec.on_exit_cb then
            pcall(spec.on_exit_cb, code)
          end
          if handle.disposed then
            return
          end
          if closes(code) then
            -- Nobody asked, so nobody is told: a window that cannot be closed right now leaves
            -- the finished terminal registered, and `close` removes it later.
            dispose(handle, handed_over)
          end
        end)
      end,
    }

    job_opts.term = true
    local ok, res = pcall(fn.jobstart, cmd, job_opts)
    local job = ok and res or -1
    if job <= 0 then
      if not (before and put_in_window(win, before)) then
        close_window(win, bufnr)
      end
      pcall(api.nvim_buf_delete, bufnr, { force = true })
      return nil, ("could not start '%s'"):format(type(cmd) == "table" and cmd[1] or cmd)
    end
    handle.job = job
    handle.started_ns = vim.uv.hrtime()
    act_at_end(handle, closes)

    registry:add(handle)
    require("terminal.bindings.keymaps").attach(bufnr)
    if spec.focus ~= false then
      registry:touch(handle)
    end
    bar.refresh()
    settle_mode(handle, spec.start_insert)
    return handle, nil
  end

  ---@param handle Terminal.Handle
  ---@param text string
  ---@return boolean ok
  ---@return string|nil err
  function backend.send(handle, text)
    if handle.exited or not handle.bufnr or not api.nvim_buf_is_valid(handle.bufnr) then
      return false, "the terminal is not running"
    end
    local ok, err = pcall(api.nvim_chan_send, handle.job, text)
    if not ok then
      return false, tostring(err)
    end
    return true, nil
  end

  ---@param handle Terminal.Handle
  ---@return boolean visible
  function backend.visible(handle)
    return handle.bufnr ~= nil
      and api.nvim_buf_is_valid(handle.bufnr)
      and #fn.win_findbuf(handle.bufnr) > 0
  end

  ---@param handle Terminal.Handle
  ---@return boolean focused
  function backend.focused(handle)
    return handle.bufnr ~= nil and api.nvim_get_current_buf() == handle.bufnr
  end

  --- Visible and focused in one answer (the facade asks every backend this way).
  ---@param handle Terminal.Handle
  ---@return Terminal.Probe
  function backend.probe(handle)
    local visible = backend.visible(handle)
    return { visible = visible, focused = visible and backend.focused(handle) }
  end

  ---@param handle Terminal.Handle
  ---@return boolean ok
  ---@return string|nil err
  function backend.focus(handle)
    if not handle.bufnr or not api.nvim_buf_is_valid(handle.bufnr) then
      return false, "the terminal buffer is gone"
    end
    local wins = fn.win_findbuf(handle.bufnr)
    if #wins == 0 then
      return false, "the terminal is hidden"
    end
    -- (the command-line window and a text lock refuse this like any other change of the window)
    local ok, err = pcall(api.nvim_set_current_win, nearest_window(wins))
    if not ok then
      return false, tostring(err)
    end
    settle_mode(handle, false)
    return true, nil
  end

  ---@param handle Terminal.Handle
  ---@param spec Terminal.SpawnSpec
  ---@return boolean ok
  ---@return string|nil err
  function backend.show(handle, spec)
    if not handle.bufnr or not api.nvim_buf_is_valid(handle.bufnr) then
      return false, "the terminal buffer is gone"
    end
    if spec.window then
      local ok, serr = put_in_window(spec.window, handle)
      if ok then
        bar.refresh()
        settle_mode(handle, spec.start_insert)
      end
      return ok, serr
    end
    local used = handle.used
    local win, err = open_window(handle.bufnr, spec)
    if not win then
      return false, err
    end
    if spec.focus == false then
      handle.used = used -- (its window was the current one for a moment only)
    end
    layout_changed()
    -- Neovim hands a buffer's window options from its last window to the next, but not out of or into
    -- a float: there the terminal would come back with the editor's line numbers (or, in a float,
    -- without the ones the user asked for).
    if handle.layout == "float" or spec.layout == "float" then
      api.nvim_win_call(win, function()
        require("terminal.core.window_options").set(
          require("terminal.config").get("window_options")
        )
      end)
    end
    handle.layout = spec.layout
    bar.refresh()
    settle_mode(handle, spec.start_insert)
    return true, nil
  end

  ---@param handle Terminal.Handle
  ---@return boolean ok
  ---@return string|nil err
  function backend.hide(handle)
    if not handle.bufnr or not api.nvim_buf_is_valid(handle.bufnr) then
      return false, "the terminal buffer is gone"
    end
    local refusal = closing_refusal(handle, true)
    if refusal then
      return false, refusal
    end
    return close_windows(handle)
  end

  ---@return Terminal.Handle[]
  function backend.list()
    local out = {}
    for _, h in ipairs(registry:list()) do
      if h.backend == "native" then
        if h.bufnr and api.nvim_buf_is_valid(h.bufnr) then
          out[#out + 1] = h
        else
          registry:remove(h.id)
        end
      end
    end
    return out
  end

  ---@param handle Terminal.Handle
  ---@param opts? Terminal.CloseOpts
  ---@return boolean ok
  ---@return string|nil err
  function backend.close(handle, opts)
    -- Whether Neovim will let the windows and the buffer go is asked FIRST, before the job is
    -- touched: a refusal leaves the terminal exactly as it was, running and registered (a pin or a
    -- replacement must not kill a command it cannot replace). The windows are NOT closed before the
    -- job is stopped: a running terminal that is shown in two windows crashed Neovim on Windows
    -- (0xC0000005, every time, however long the pause) when `jobstop` followed the closing of its
    -- windows within one call; stopping the job first does not.
    local refusal = closing_refusal(handle)
    if refusal then
      return false, refusal
    end
    -- Set first: from here on the exit of the job is the answer to this call, not an `on_exit` event.
    handle.disposed = true
    -- Is the process still alive? Asked of the process, not of the exit flag: inside a `TermClose`
    -- handler the job is reaped but its `on_exit` is queued behind the handler. Asked BEFORE
    -- `jobstop`, because after it `jobwait` ignores its timeout.
    local running = handle.job ~= nil
      and not handle.exited
      and fn.jobwait({ handle.job }, 0)[1] == -1
    if running then
      -- Not right after another window opened or closed (see LAYOUT_SETTLE_MS).
      settle_layout()
      -- A fork that has not exec'd yet gets SIGKILL first, which runs no handler (M.may_be_unexeced_fork).
      local pid_ok, pid = pcall(fn.jobpid, handle.job)
      if pid_ok and M.may_be_unexeced_fork(handle) then
        pcall(vim.uv.kill, pid, "sigkill")
      end
      -- On Windows the job's own process is killed, never `jobstop`: Neovim ends every process whose parent pid equals
      -- the job's there, without comparing start times, so it can take a stranger along whose dead parent had that pid
      -- before. What the program started on its console ends with the console (ConPTY), a program it detached stays.
      local killed = not M.forks and pid_ok and vim.uv.kill(pid, "sigkill") == 0
      if not killed then
        pcall(fn.jobstop, handle.job)
      end
      -- Let the job actually end before its buffer goes away: deleting the buffer of a job that
      -- is still shutting down crashed Neovim 0.12 on Windows (0xC0000005, headless, splits).
      -- The wait is on the exit flag, which `on_exit` sets from a scheduled callback (`vim.wait`
      -- runs those). `jobwait` cannot time this: once `jobstop` was called it ignores its timeout
      -- and returns -3 after Neovim's own kill, never -1 for a job that is still alive.
      local stopped = vim.wait(JOB_STOP_WAIT_MS, function()
        return handle.exited == true
      end, 10)
      if not stopped then
        if killed then
          -- The kill did not end it: `jobstop` is what is left.
          pcall(fn.jobstop, handle.job)
        end
        -- Still running after the wait: the terminal is removed anyway (the user asked for it),
        -- but a job that survives its own `jobstop` is worth a line.
        vim.schedule(function()
          require("terminal.notify").warn(
            ("terminal '%s': the job did not stop within %d ms"):format(
              handle.name,
              JOB_STOP_WAIT_MS
            )
          )
        end)
        -- Neovim ends such a job itself after a few seconds; the buffer must not be deleted
        -- before that (the ConPTY crash above).
        pcall(fn.jobwait, { handle.job }, JOB_KILL_WAIT_MS)
      end
    end
    -- The windows, now that nothing runs in them. The refusals that can be known were asked about
    -- above; one that could not (the editor changed while the job was stopping) leaves a finished
    -- terminal that is still registered, so the next `close` finishes the job.
    if opts and opts.successor then
      -- (only now, for the same reason: the window stayed as it was until the job had ended)
      hand_over(handle)
    end
    local ok, err = close_windows(handle)
    if ok then
      ok, err = remove_buffer(handle)
    end
    if not ok then
      handle.disposed = nil
      return false, err
    end
    return true, nil
  end

  return backend
end

return M
