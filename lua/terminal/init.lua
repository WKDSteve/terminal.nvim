---@module 'terminal'
--- Public facade of terminal.nvim: named terminals, the same API for every backend.
---
--- Every function resolves the target the same way: the *project root* (see
--- `terminal.core.context`) plus a *name* identify a terminal. A count means the terminal with that
--- number (`terminal.core.registry`): `toggle({ count = 3 })`. Without a name and a count `toggle()`
--- is about the terminal in use, every other function about the configured default name.
---
--- Failures are returned as `nil, err` (or `false, err`); only a programmer error such as an
--- invalid navigation direction raises. `open`, `toggle`, `send`, `run`, `pin` and `adopt` also
--- show the failure to the user, since they are actions the user asked for; `hide` and `close`
--- only answer (the `:Terminal` command shows their reason), so a script can probe with them.
--- The `Terminal.Handle` tables the functions return are live references into the registry: read
--- them, never write to them.
---@see terminal.core.context
---@see terminal.backends
---@see terminal.core.registry

local config = require("terminal.config")
local context = require("terminal.core.context")
local backends = require("terminal.backends")
local registry_mod = require("terminal.core.registry")
local notify = require("terminal.notify")

local M = {}

---@type Terminal.State
local state = {
  ready = false,
  registry = registry_mod.new(),
  backends = {},
  backend = nil,
  env = {},
  unavailable = {},
  queued = {},
  deps = context.from_editor(),
}

---@internal
---@return table<string, string|nil>
local function environment()
  return require("terminal.core.env").read()
end

---@internal
--- Show a problem to the user (deferred, so a command run from a script never surfaces a raw error).
---@param err string|nil # nil is reported as an unknown error
---@return nil
local function fail(err)
  vim.schedule(function()
    notify.error(err or "unknown error")
  end)
end

---@internal
---@param name string
---@param cwd string
---@param root string
---@param extra? Terminal.SpawnExtra
---@return Terminal.SpawnSpec
local function build_spec(name, cwd, root, extra)
  extra = extra or {}
  local env = config.get("env")
  local start_insert = extra.start_insert
  if start_insert == nil then
    start_insert = config.get("start_insert")
  end
  return {
    name = name,
    root = root,
    cwd = cwd,
    cmd = config.shell_command(),
    env = next(env) ~= nil and env or nil,
    number = extra.number,
    window = extra.window,
    layout = extra.layout or config.get("layout"),
    float = config.get("float"),
    split = config.get("split"),
    start_insert = start_insert,
    focus = extra.focus,
    on_exit = config.get("on_exit"),
    on_exit_cb = extra.on_exit_cb,
  }
end

---@internal
--- The window title and the `float` overrides of a `run` with `direct`, put on a spec built from
--- the configuration.
---@param spec Terminal.SpawnSpec
---@param title? string
---@param float? table
---@return nil
local function with_window(spec, title, float)
  spec.title = title
  if float then
    spec.float = vim.tbl_extend("force", spec.float or {}, float)
  end
end

---@internal
--- `run`'s `close` mapped to the backend's `on_exit` mode.
local CLOSE_MODES = { always = "close", success = "close_on_success", never = "keep" }

---@internal
--- What a `run` with `direct` was given (`close`, `title`, `float`), put on a spec built from the
--- configuration: the exit handling, the window and the record itself, so the terminal it starts
--- keeps them for a saved session. Used by `run` and by a `pin` that starts the native terminal
--- again.
---@param spec Terminal.SpawnSpec
---@param rerun? Terminal.RunRecord nil: the spec stays as it is (a plain shell)
---@return nil
local function with_rerun(spec, rerun)
  if type(rerun) ~= "table" then
    return
  end
  with_window(spec, rerun.title, rerun.float)
  spec.on_exit = CLOSE_MODES[rerun.close or "never"] or spec.on_exit
  -- Kept on the handle for a `pin`; a session sidecar never gets it (`sessions.run_fields`).
  if rerun.env and next(rerun.env) ~= nil then
    spec.env = vim.tbl_extend("force", spec.env or {}, rerun.env)
  end
  spec.rerun = vim.deepcopy(rerun)
end

---@internal
--- The multiplexer backend `name`, registered on first use.
---@param name string "wezterm" or "tmux"
---@return Terminal.Backend|nil
---@return string|nil reason # Why it is not usable
local function multiplexer(name)
  if not vim.list_contains(backends.MULTIPLEXERS, name) then
    return nil, "not a multiplexer backend (use tmux or wezterm)"
  end
  local existing = state.backends[name]
  if existing then
    return existing, nil
  end
  if state.unavailable[name] then
    return nil, state.unavailable[name]
  end
  local mod = require("terminal.backends." .. name)
  local ok, reason = mod.available(state.env)
  if not ok then
    state.unavailable[name] = reason or "not available"
    return nil, state.unavailable[name]
  end
  state.backends[name] = mod.new(state.registry)
  return state.backends[name], nil
end

local project_of ---@type fun(root: string): Terminal.Project (defined below)

--- Set the plugin up. Safe to call again: the options are replaced, the terminals stay.
---@param opts Terminal.Options|nil
---@return nil
function M.setup(opts)
  config.setup(opts)
  state.registry:set_default(config.get("default_name"))

  local native = require("terminal.backends.native").new(state.registry)
  state.backends = { native = native }
  state.unavailable = {}
  local env = environment()
  state.env = env
  -- A multiplexer backend is looked at (and registered) only when the config names it, or later
  -- when `pin` or a pinned terminal needs it: whether its CLI is installed is a lookup over
  -- $PATH, which is slow on Windows (docs/backends.md) -- not something every startup pays.
  local wanted = config.get("backend")
  local reason
  if vim.list_contains(backends.MULTIPLEXERS, wanted) then
    local _, why = multiplexer(wanted)
    reason = why
  end
  local name, note = backends.resolve(wanted, env, state.backends)
  if note and reason then
    note = ("backend '%s' is not available (%s) -- using native"):format(wanted, reason)
  end
  state.backend = state.backends[name]
  if note then
    vim.schedule(function()
      notify.warn(note)
    end)
  end

  state.ready = true
  -- Each part on its own: a failure in one (a binding that cannot be created) must not leave
  -- status export and navigation unconfigured.
  local steps = {
    { "bindings", require("terminal.bindings").setup },
    {
      "bar",
      function()
        require("terminal.bar").setup(state.registry, project_of)
      end,
    },
    {
      "status",
      function()
        require("terminal.status").setup(config.get_all(), env)
      end,
    },
    {
      "navigation",
      function()
        require("terminal.navigate").setup(config.get_all(), env)
      end,
    },
    {
      "sessions",
      function()
        require("terminal.sessions").setup(config.get_all())
      end,
    },
    {
      -- "Terminal here" on a node of a tree view: an entry at lib.nvim's registry, read by
      -- filetree.nvim's own tree when there is one. `tree = false` leaves it out.
      "tree",
      function()
        local integration = require("terminal.integrations.tree")
        local tree = config.get("tree")
        if tree == false then
          integration.unregister()
        elseif type(tree) == "table" then
          integration.register(tree)
        else
          integration.register()
        end
      end,
    },
  }
  for _, step in ipairs(steps) do
    local ok, err = pcall(step[2])
    if not ok then
      fail(("setup: %s failed: %s"):format(step[1], tostring(err)))
    end
  end
end

---@internal
---@return Terminal.Backend
local function backend()
  if not state.ready then
    M.setup()
  end
  return state.backend
end

---@internal
--- The backend that owns `handle` (a pinned terminal lives in another backend than the default).
---@param handle Terminal.Handle
---@return Terminal.Backend
local function backend_of(handle)
  return state.backends[handle.backend] or multiplexer(handle.backend) or backend()
end

---@internal
--- Where `handle` is and whether it has focus: one question to its backend (a multiplexer answers
--- with ONE process instead of one per question). nil = the backend could not say; the terminal
--- is then assumed to be there and is never replaced on the strength of a failed query.
---@param b Terminal.Backend
---@param handle Terminal.Handle
---@return Terminal.Probe|nil
local function probe(b, handle)
  return (b.probe(handle))
end

---@internal
--- The boundary check of every public function that takes a target. The facade is a system
--- boundary (user config, other plugins call it), so a wrong type is reported with a reason
--- instead of raising from deep inside; `count` is checked where the name is made.
---@param target any
---@return string|nil err
local function check_target(target)
  if target == nil then
    return nil
  end
  if type(target) ~= "table" then
    return ("target must be a table, got %s"):format(type(target))
  end
  if target.name ~= nil and (type(target.name) ~= "string" or target.name == "") then
    return "target.name must be a non-empty string"
  end
  if target.layout ~= nil and not vim.list_contains(backends.LAYOUTS, target.layout) then
    return ("unknown layout %s (use float, split, vsplit or tab)"):format(tostring(target.layout))
  end
  if target.focus ~= nil and type(target.focus) ~= "boolean" then
    return "target.focus must be a boolean"
  end
  if target.dir ~= nil and (type(target.dir) ~= "string" or target.dir == "") then
    return "target.dir must be a non-empty string"
  end
  local number = target.number
  if number ~= nil and (type(number) ~= "number" or number < 1 or number % 1 ~= 0) then
    return "target.number must be a whole number from 1 up"
  end
  return nil
end

---@internal
--- Resolve target name, working directory and project root for one call. A call resolves ONCE and
--- hands the result on (`Terminal.Resolved`).
---
--- With `target.dir` the directory decides all three: the terminal starts there, belongs to the
--- project of that directory, and (without `name` and `count`) is named after the folder. A
--- directory per call is a terminal of its own and never a `cd` typed into the project's terminal:
--- a typed line needs the quoting of whatever shell runs there, lands in whatever program has the
--- prompt, and moves a terminal the user is working in.
---@param target Terminal.Target|Terminal.NewOpts|nil
---@param fallback? string The name without `name`, `count` and a folder name (default: `default_name`)
---@return string|nil name # nil when the target is invalid
---@return string cwd_or_err # The working directory, or the reason the target is invalid
---@return string|nil root
---@return integer|nil number The number the count asked for
local function resolve(target, fallback)
  local bad = check_target(target)
  if bad then
    return nil, bad
  end
  target = target or {}
  local cwd, root, folder
  if target.dir ~= nil then
    cwd, root, folder = context.resolve_dir(target.dir, state.deps)
    if not cwd then
      return nil, root
    end
  else
    cwd, root = context.resolve(config.get("cwd"), state.deps)
  end
  if target.name then
    return target.name, cwd, root, target.number
  end
  local number, nerr = context.number_for_count(target.count)
  if nerr then
    return nil, nerr
  elseif not number then
    return folder or fallback or config.get("default_name"), cwd, root, target.number
  end
  ---@cast root string
  local existing = state.registry:find_number(root, number)
  return existing and existing.name or state.registry:name_for(root, number), cwd, root, number
end

---@internal
--- `resolve` into a record, or `nil, err`.
---@param target Terminal.Target|Terminal.NewOpts|nil
---@param fallback? string See `resolve`
---@return Terminal.Resolved|nil
---@return string|nil err
local function resolved(target, fallback)
  local name, cwd, root, number = resolve(target, fallback)
  if not name then
    return nil, cwd
  end
  return { name = name, cwd = cwd, root = root, number = number }, nil
end

---@internal
--- The terminal the cursor is in, whatever project the working directory is in.
---@return Terminal.Handle|nil
local function terminal_here()
  return state.registry:find_by_buf(vim.api.nvim_get_current_buf())
end

--- The name of the terminal the cursor is in, nil when it is in none. `:Terminal hide` and `close`
--- without a name mean that one.
---@return string|nil
function M.name_here()
  local here = terminal_here()
  return here and here.name or nil
end

---@internal
--- The window a call switches in: with the cursor in a terminal another one of its project takes that
--- one's place. nil: it gets a window of its own, because the cursor is elsewhere, the caller names a
--- layout or does not want the focus, or the terminal belongs to another project.
---@param root string
---@param layout Terminal.Layout|nil
---@param focus boolean
---@return integer|nil win
local function switch_window(root, layout, focus)
  local here = terminal_here()
  if here and here.root == root and focus and not layout then
    return vim.api.nvim_get_current_win()
  end
  return nil
end

---@internal
--- What a restarted terminal takes over from the one it replaces.
---@param spec Terminal.SpawnSpec
---@param old Terminal.Handle|nil
---@return nil
local function take_over(spec, old)
  if old then
    spec.number = old.number
  end
end

---@internal
--- The live terminal for this target, or nil (an exited one counts as gone).
---@param root string
---@param name string
---@return Terminal.Handle|nil
local function find_live(root, name)
  local h = state.registry:find(root, name)
  if h and h.exited then
    return nil
  end
  return h
end

---@internal
--- End `handle` so that its name is free. Ending a job runs its `on_exit`, and one that keeps a
--- command alive starts it again under the same name while `close` still waits: the caller's own
--- start would then replace that terminal in the registry and leave it running, out of reach. So what
--- was started meanwhile is ended as well, once; a name that is taken yet again is not free.
---@param handle Terminal.Handle
---@return boolean ok
---@return string|nil err
local function vacate(handle)
  local id = handle.id
  local current = handle ---@type Terminal.Handle|nil
  for _ = 1, 2 do
    ---@cast current Terminal.Handle
    local closed, err = backend_of(current).close(current)
    if not closed then
      return false, err
    end
    current = state.registry:get(id)
    if not current then
      return true, nil
    end
  end
  return false, "it is started again whenever it ends (its on_exit)"
end

---@type Terminal.Host
local host = {
  fail = fail,
  resolve = resolve,
  find_live = find_live,
  backend_of = backend_of,
  vacate = vacate,
  multiplexer = multiplexer,
  backend = backend,
  build_spec = build_spec,
  with_rerun = with_rerun,
  state = state,
}

--- Why a text for the program of a `run` with `direct` that has ended is not sent: a new shell would
--- take its place and run it.
local ENDED_PROGRAM =
  "the program started with `direct` has ended, the text was not sent (a new shell would run it)"

---@internal
--- `open`, optionally with what the caller already learned: `known` (`toggle` has probed the
--- terminal, so the multiplexer is not asked a second time) and `at` (the call's resolved target).
---@param target Terminal.Target|Terminal.NewOpts|nil
---@param known? Terminal.OpenKnown
---@param at? Terminal.Resolved
---@return Terminal.Handle|nil handle
---@return string|nil err
local function open_impl(target, known, at)
  local default = backend()
  if not at then
    local rerr
    at, rerr = resolved(target)
    if not at then
      fail(rerr)
      return nil, rerr
    end
  end
  local name, cwd, root = at.name, at.cwd, at.root
  local focus = not (target and target.focus == false)
  local layout = target and target.layout or nil
  local previous = vim.api.nvim_get_current_win()
  -- Without focus the terminal must not grab Insert mode either; nil = the configured default.
  local start_insert = nil
  if not focus then
    start_insert = false
  end

  local window = switch_window(root, layout, focus)

  local handle, where
  if known then
    handle, where = known.handle, known.where
  else
    handle = find_live(root, name)
    where = handle and probe(backend_of(handle), handle)
  end
  local b = handle and backend_of(handle) or default
  local gone ---@type Terminal.Handle|nil
  if handle and where and not where.visible and not b.show then
    -- What was typed for the program of a `run` with `direct` is not put into a new shell.
    if target and target.refuse_successor and handle.rerun then
      return nil, ENDED_PROGRAM
    end
    -- A backend that cannot show a hidden terminal again (a pane the user closed): start a new
    -- one. The pane is known to be gone; `close` only has to forget it.
    b.close(handle, { gone = true })
    gone, handle = handle, nil
  end
  local focus_err
  if handle then
    if where == nil or where.visible then
      if focus then
        local ok, ferr = b.focus(handle)
        if not ok then
          focus_err = ("terminal '%s': %s"):format(name, ferr or "cannot focus")
          fail(focus_err)
        else
          state.registry:touch(handle)
        end
      end
      return handle, focus_err
    end
    local spec = build_spec(name, cwd, root, {
      layout = layout,
      start_insert = start_insert,
      focus = focus,
      window = window,
    })
    -- A `run` with `direct` shows again with the title and float it was started with.
    local rerun = handle.rerun or {}
    with_window(spec, rerun.title, rerun.float)
    local ok, err = b.show(handle, spec)
    if not ok then
      fail(("terminal '%s': %s"):format(name, err or "cannot show"))
      return nil, err
    end
  else
    local stale = state.registry:find(root, name)
    if stale then
      if stale == terminal_here() then
        window = nil -- (its own window, which closes with it)
      end
      local closed, cerr = backend_of(stale).close(stale)
      if not closed then
        -- Still registered (its window will not close): a new terminal under the same id would
        -- replace its entry and orphan it.
        local msg = ("terminal '%s': cannot replace the earlier one: %s"):format(
          name,
          cerr or "cannot close"
        )
        fail(msg)
        return nil, msg
      end
    end
    local spec = build_spec(name, cwd, root, {
      layout = layout,
      start_insert = start_insert,
      focus = focus,
      number = at.number,
      window = window,
    })
    take_over(spec, gone or stale)
    local err
    handle, err = default.spawn(spec)
    if not handle then
      fail(("terminal '%s': %s"):format(name, err or "cannot start"))
      return nil, err
    end
    -- Texts may still wait for an earlier pane of this name that turned out to be gone: they follow
    -- into this one (`deliver_queued`).
    local before = state.queued[handle.id]
    if before and before.gone then
      before.replaced_by = handle
      state.queued[handle.id] = handle
    end
    if focus then
      state.registry:touch(handle)
    end
  end

  if not focus and vim.api.nvim_win_is_valid(previous) then
    vim.api.nvim_set_current_win(previous)
  end
  return handle, nil
end

--- Show the terminal (creating it when needed) and focus it.
---
--- With `focus = false` the terminal appears but the window that was current stays current.
---@param target Terminal.Target|nil
---@return Terminal.Handle|nil handle # Live reference into the registry: read it, never write to it
---@return string|nil err
function M.open(target)
  return open_impl(target, nil, nil)
end

---@internal
--- Hide `handle`. Never reports to the user, whatever the outcome: the caller decides what to do
--- with `false, reason`.
---@param handle Terminal.Handle
---@return boolean hidden
---@return string|nil err
local function hide_handle(handle)
  local ok, err = backend_of(handle).hide(handle)
  if not ok then
    return false, ("terminal '%s': %s"):format(handle.name, err or "cannot hide")
  end
  return true, nil
end

--- Hide the terminal's window; the job keeps running. Answers, does not report: a failure
--- (including "there is no such terminal") is returned, not shown; the `:Terminal hide` command
--- shows it.
---@param target Terminal.Target|nil
---@return boolean hidden
---@return string|nil err # Why not (also when there is no such terminal)
function M.hide(target)
  backend()
  local at, rerr = resolved(target)
  if not at then
    return false, rerr
  end
  local handle = find_live(at.root, at.name)
  if not handle then
    return false, ("no terminal '%s' in this project"):format(at.name)
  end
  return hide_handle(handle)
end

---@internal
--- Give the focus to a terminal that is on the screen.
---@param handle Terminal.Handle
---@return boolean ok
---@return string|nil err # Reported to the user already
local function focus_impl(handle)
  local ok, err = backend_of(handle).focus(handle)
  if not ok then
    local msg = ("terminal '%s': %s"):format(handle.name, err or "cannot focus")
    fail(msg)
    return false, msg
  end
  state.registry:touch(handle)
  -- Insert mode belongs to a Neovim window; a multiplexer pane takes its own input, and
  -- Neovim must stay in Normal mode in the pane the user just left.
  if handle.backend == "native" and not handle.exited and config.get("start_insert") then
    vim.cmd("startinsert")
  end
  return true, nil
end

---@internal
--- Go to a terminal, also one whose job has ended: focus it where it is on the screen, else show it (in
--- the window of the terminal the cursor is in, see `switch_window`). Never hides.
---@param handle Terminal.Handle
---@return boolean ok
---@return string|nil err
local function go_to(handle)
  local where = probe(backend_of(handle), handle)
  if where and where.focused then
    return true, nil
  elseif where == nil or where.visible then
    return focus_impl(handle)
  end
  local at = { name = handle.name, cwd = handle.cwd or handle.root, root = handle.root }
  local shown, err = open_impl(nil, { handle = handle, where = where }, at)
  return shown ~= nil, err
end

---@internal
--- What `toggle`, `next` and `prev` are about outside of the terminals: the one of this project that was
--- used last; when none has had the focus yet (a restored session, `focus = false`) the one with the
--- lowest number; nil when the project has none (the default terminal is started then). One whose job
--- has ended is not picked: the key would come back to it for ever, and `open` starts a new shell in its
--- place.
---@param root string
---@return Terminal.Handle|nil
local function in_use(root)
  -- (`by_use`: the used ones by when, then the others by their number)
  for _, h in ipairs(state.registry:by_use(root)) do
    if not h.exited and not h.disposed then
      return h
    end
  end
  return nil
end

---@internal
--- Hide a terminal and say when that is refused.
---@param handle Terminal.Handle
---@return boolean ok
---@return string|nil err
local function hide_or_say(handle)
  local hidden, err = hide_handle(handle)
  if not hidden then
    fail(err)
  end
  return hidden, err
end

---@internal
--- The end of every toggle: focus `handle` when it is visible elsewhere, hide it when it has focus, show
--- it when it is hidden; without one start the terminal `at` names.
---@param handle Terminal.Handle|nil
---@param at Terminal.Resolved
---@param target? Terminal.Target
---@return boolean ok
---@return string|nil err
local function toggle_impl(handle, at, target)
  ---@type Terminal.OpenKnown|nil
  local known
  if handle then
    local where = probe(backend_of(handle), handle)
    if where == nil or where.visible then
      if where and where.focused then
        return hide_or_say(handle)
      end
      return focus_impl(handle)
    end
    known = { handle = handle, where = where }
  end
  local opened, err = open_impl(target, known, at)
  return opened ~= nil, err
end

---@internal
--- The directory a new terminal of the project `root` starts in: the one a call from here would take
--- when that is in this project, else the project's own.
---@param root string
---@return string
local function cwd_in(root)
  local cwd, current = context.resolve(config.get("cwd"), state.deps)
  return current == root and cwd or root
end

---@internal
--- Toggle the terminal in use of the project `root`: hide the one the cursor is in, else bring back
--- `in_use`, else start the default one.
---@param root string
---@param target? Terminal.Target
---@return boolean ok
---@return string|nil err
local function toggle_in(root, target)
  local here = terminal_here()
  if here and here.root == root then
    return hide_or_say(here)
  end
  local handle = in_use(root)
  return toggle_impl(handle, {
    name = handle and handle.name or config.get("default_name"),
    cwd = handle and handle.cwd or cwd_in(root),
    root = root,
  }, target)
end

--- Toggle: focus when it is visible elsewhere, hide when it has focus, show when it is hidden,
--- create when it does not exist.
---
--- Without a name, a count and a directory it is about the terminal in use: with the cursor in a
--- terminal that one is hidden, elsewhere the one of this project that was used last comes back (when
--- none has been used yet the running one with the lowest number, when none runs the default terminal
--- is started). A count means the terminal with that number, also when its job has ended: its output is
--- shown, no shell takes its place.
---@param target Terminal.Target|nil
---@return boolean ok
---@return string|nil err
function M.toggle(target)
  backend()
  local at, rerr = resolved(target)
  if not at then
    fail(rerr)
    return false, rerr
  end
  local counted = target ~= nil and (target.count or 0) ~= 0
  if not target or not (target.name or target.dir or counted) then
    return toggle_in(at.root, target)
  end
  local handle
  if not target.name and counted and at.number then
    handle = state.registry:find_number(at.root, at.number)
  end
  return toggle_impl(handle or find_live(at.root, at.name), at, target)
end

---@internal
--- The project a call without a target is about.
---@return string root
local function project_root()
  local _, root = context.resolve(config.get("cwd"), state.deps)
  return root
end

--- Go to the terminal with number `number` of this project, in the same window when the cursor is in a
--- terminal. Unlike `toggle({ count = number })` it neither hides nor starts anything: a number nobody
--- has is reported.
---@param number integer
---@return boolean ok
---@return string|nil err
function M.switch(number)
  backend()
  local n, err = context.number_for_count(number)
  local handle = n and state.registry:find_number(project_root(), n)
  if not handle then
    err = err or ("no terminal %s in this project"):format(tostring(n or number))
    fail(err)
    return false, err
  end
  return go_to(handle)
end

---@internal
--- Go `delta` terminals on in the order of the numbers, round the ends. A pane is left out: it is no
--- neighbour in this window. Outside of a terminal the one in use comes back first (`in_use`).
---@param delta 1|-1
---@param root string The project
---@return boolean ok
---@return string|nil err
local function step(delta, root)
  local here = terminal_here()
  if not here or here.root ~= root then
    local handle = in_use(root)
    if handle then
      return go_to(handle)
    end
    local at = { name = config.get("default_name"), cwd = cwd_in(root), root = root }
    local opened, err = open_impl(nil, nil, at)
    return opened ~= nil, err
  end
  local ring = vim.tbl_filter(function(h)
    return h.backend == "native" and not h.disposed
  end, state.registry:by_number(root))
  for i, h in ipairs(ring) do
    if h == here then
      return go_to(ring[(i - 1 + delta) % #ring + 1])
    end
  end
  return true, nil
end

--- Go to the terminal with the next number (after the last one the first).
---@return boolean ok
---@return string|nil err
function M.next()
  backend()
  return step(1, project_root())
end

--- Go to the terminal with the previous number (before the first one the last).
---@return boolean ok
---@return string|nil err
function M.prev()
  backend()
  return step(-1, project_root())
end

---@internal
--- `new` in the project `root`.
---@param opts Terminal.NewOpts
---@param root string
---@param cwd string
---@return Terminal.Handle|nil handle
---@return string|nil err
local function new_impl(opts, root, cwd)
  ---@type integer|nil
  local number = state.registry:free_number(root)
  local name = opts.name or state.registry:name_for(root, number)
  local spelled = opts.name and registry_mod.spelled(name)
  if spelled then
    -- "3" is the terminal with number 3 everywhere else, so it gets that number or is refused
    number = spelled
    local holder = state.registry:find_number(root, number)
    if number == 1 or (holder and holder.name ~= name) then
      local err = ("number %s is taken by terminal '%s'"):format(
        name,
        holder and holder.name or config.get("default_name")
      )
      fail(err)
      return nil, err
    end
  end
  if find_live(root, name) then
    local err = ("there is a terminal '%s' in this project already"):format(name)
    fail(err)
    return nil, err
  end
  return open_impl(opts, nil, { name = name, cwd = cwd, root = root, number = number })
end

--- Start a new terminal with the smallest free number from 2 up, without having to know one. With the
--- cursor in a terminal it takes that one's place in the window, unless `layout` is named.
---@param opts? Terminal.NewOpts
---@return Terminal.Handle|nil handle
---@return string|nil err
function M.new(opts)
  backend()
  opts = opts or {}
  local at, err = resolved(opts)
  if not at then
    fail(err)
    return nil, err
  end
  return new_impl(opts, at.root, at.cwd)
end

---@internal
--- Close `handle`. Its window goes to the terminal that was used before it. Answers, does not report.
---@param handle Terminal.Handle
---@return boolean closed
---@return string|nil err
local function close_handle(handle)
  local ok, err = backend_of(handle).close(handle, { successor = true })
  if not ok then
    return false, ("terminal '%s': %s"):format(handle.name, err or "cannot close")
  end
  return true, nil
end

---@internal
--- Close the terminal `at` names. Answers, does not report.
---@param at Terminal.Resolved
---@return boolean closed
---@return string|nil err
local function close_impl(at)
  local handle = state.registry:find(at.root, at.name)
  if not handle then
    return false, ("no terminal '%s' in this project"):format(at.name)
  end
  return close_handle(handle)
end

--- Close the terminal the cursor is in. While its command or shell runs it asks first; one that has ended is
--- closed at once.
---@return boolean ok `false`: the cursor is in no terminal, or it could not be closed
---@return string|nil err
function M.close_here()
  backend()
  local here = terminal_here()
  if not here then
    local err = "the cursor is in no terminal of this plugin"
    fail(err)
    return false, err
  end
  local project = project_of(here.root)
  if here.exited then
    return project.close(here)
  end
  require("lib.nvim.ui.dialog").confirm({
    question = ("Close the terminal '%s'? What runs in it is stopped."):format(here.name),
    kind = "danger",
    default = 2,
    on_answer = function(yes)
      -- (it may have ended while the question was open: then there is nothing left to do)
      if yes == true and state.registry:get(here.id) == here then
        project.close(here)
      end
    end,
  })
  return true, nil
end

--- Ask for a name, then start a new terminal with it in the project of the terminal the cursor is in (elsewhere the
--- current project). An empty answer starts one without a name, a cancelled one none.
---@return nil
function M.new_named()
  backend()
  local root = project_root()
  local cwd = cwd_in(root)
  require("lib.nvim.ui.dialog").input({ prompt = "Name of the new terminal" }, function(answer)
    if answer == nil then
      return
    end
    local name = vim.trim(answer)
    new_impl({ name = name ~= "" and name or nil }, root, cwd)
  end)
end

--- Give a terminal another name; its number stays. Native terminals only: the name of a pane is a mark on
--- the pane, by which another Neovim finds it. The default terminal (number 1) keeps its name.
---@param target? Terminal.Target Without a name or a count: the terminal the cursor is in
---@param name string
---@return boolean ok
---@return string|nil err
function M.rename(target, name)
  backend()
  local function refuse(err)
    fail(err)
    return false, err
  end
  if type(name) ~= "string" or vim.trim(name) == "" then
    return refuse("rename: the new name must be a non-empty string")
  end
  name = vim.trim(name)
  local bad = check_target(target)
  if bad then
    return refuse(bad)
  end
  local handle
  if target == nil or (target.name == nil and target.count == nil and target.dir == nil) then
    handle = terminal_here()
    if not handle then
      return refuse("rename: the cursor is in no terminal of this plugin")
    end
  else
    local at, rerr = resolved(target)
    if not at then
      return refuse(rerr)
    end
    handle = state.registry:find(at.root, at.name)
    if not handle then
      return refuse(("no terminal '%s' in this project"):format(at.name))
    end
  end
  if handle.name == name then
    return true, nil
  end
  local default = config.get("default_name")
  local queue = require("terminal.core.send_queue")
  if handle.backend ~= "native" then
    return refuse(
      ("terminal '%s' is a %s pane, its name is fixed"):format(handle.name, handle.backend)
    )
  elseif handle.name == default or name == default then
    return refuse(("'%s' is the name of terminal 1 and stays with it"):format(default))
  elseif state.registry:find(handle.root, name) then
    return refuse(("there is a terminal '%s' in this project already"):format(name))
  elseif (registry_mod.spelled(name) or handle.number) ~= handle.number then
    return refuse(
      ("'%s' is the terminal with that number, this one is number %d"):format(name, handle.number)
    )
  elseif not queue.idle() and state.queued[registry_mod.make_id(handle.root, name)] then
    return refuse(("text is still waiting for a terminal '%s'"):format(name))
  end
  local queued = state.queued[handle.id]
  state.queued[handle.id] = nil
  state.registry:rename(handle, name)
  state.queued[handle.id] = queued
  if handle.rerun then
    handle.rerun.title = nil -- (the frame and the bar show the title before the name)
  end
  require("terminal.backends.native").retitle(handle)
  return true, nil
end

---@internal
--- The terminals of ONE project, for what is shown to the user and acted on later: the overview and the
--- winbar. There the cursor can be in a buffer that says nothing about the project, or the window can
--- show something else by then, so nothing here asks where the editor is: a terminal is meant by its
--- handle, everything else by `root`.
---@param root string
---@return Terminal.Project
function project_of(root)
  ---@param handle Terminal.Handle
  ---@return boolean there
  ---@return string|nil err
  local function still_there(handle)
    if state.registry:get(handle.id) == handle then
      return true, nil
    end
    local err = ("the terminal '%s' is gone"):format(handle.name)
    fail(err)
    return false, err
  end
  local self = { root = root }
  function self.terminals()
    return vim.tbl_filter(function(h)
      return not h.disposed
    end, state.registry:by_number(root))
  end
  function self.go(handle)
    local there, err = still_there(handle)
    if not there then
      return false, err
    end
    return go_to(handle)
  end
  function self.close(handle)
    local there, err = still_there(handle)
    if not there then
      return false, err
    end
    local closed
    closed, err = close_handle(handle)
    if not closed then
      fail(err)
    end
    return closed, err
  end
  function self.new()
    local handle, err = new_impl({}, root, cwd_in(root))
    return handle ~= nil, err
  end
  function self.next()
    return step(1, root)
  end
  function self.prev()
    return step(-1, root)
  end
  function self.toggle()
    return toggle_in(root)
  end
  function self.overview()
    local ok, err = require("terminal.overview").toggle(self)
    if not ok then
      fail(err)
    end
    return ok, err
  end
  return self
end

--- Show the terminals of this project with their state in a small window, where a digit goes to one, `x`
--- closes one and `+` starts one. Called while it is open it closes it.
---@return boolean ok
---@return string|nil err
function M.overview()
  backend()
  return project_of(project_root()).overview()
end

--- Stop the terminal's job and remove it. Answers, does not report (like `hide`).
---
--- When it is on the screen, the terminal of the project that was used before it appears in the same
--- window; the window closes with the last one. Closing a hidden terminal shows nothing.
---@param target Terminal.Target|nil
---@return boolean closed
---@return string|nil err # Why not (also when there is no such terminal)
function M.close(target)
  backend()
  local at, rerr = resolved(target)
  if not at then
    return false, rerr
  end
  return close_impl(at)
end

--- The terminals of the current project (all projects with `all = true`).
---@param all? boolean
---@return Terminal.Handle[] handles # Live references into the registry: read them, never write
function M.list(all)
  backend()
  -- Prune the handles whose buffer or pane is gone; a backend is asked once, and only when it
  -- owns a handle.
  local asked = {}
  for _, h in ipairs(state.registry:list()) do
    local b = backend_of(h)
    if not asked[b] then
      asked[b] = true
      b.list()
    end
  end
  if all then
    return state.registry:list()
  end
  local _, root = context.resolve(config.get("cwd"), state.deps)
  return state.registry:list(root)
end

--- The names of this project's terminals (all projects with `all = true`), straight from the
--- registry: no multiplexer is asked, so a pane the user closed a moment ago can still be named.
--- Cheap enough for completion on every key; `list` is the exact answer.
---@param all? boolean
---@return string[] names # In creation order
function M.names(all)
  backend()
  local root
  if not all then
    local _, project = context.resolve(config.get("cwd"), state.deps)
    root = project
  end
  return vim.tbl_map(function(h)
    return h.name
  end, state.registry:list(root))
end

--- What an in-editor statusline shows ("2 terminals", the active name). Built to be called on every
--- redraw: it reads the registry only and never asks a multiplexer, never sets the plugin up (before
--- `setup` there is nothing to count) and never formats; ui.nvim renders it.
---@return Terminal.Summary
function M.summary()
  local out = { count = 0, visible = 0 }
  if not state.ready then
    return out
  end
  local _, root = context.resolve(config.get("cwd"), state.deps)
  local current_buf = vim.api.nvim_get_current_buf()
  for _, h in ipairs(state.registry:list(root)) do
    if not h.exited and not h.disposed then
      out.count = out.count + 1
      if h.bufnr and vim.api.nvim_buf_is_valid(h.bufnr) then
        if vim.fn.bufwinid(h.bufnr) ~= -1 then
          out.visible = out.visible + 1
        end
        if h.bufnr == current_buf then
          out.current = h.name
        end
      end
    end
  end
  return out
end

---@internal
--- The terminal that took the place of `handle` after its pane was gone (`handle` without one).
---@param handle Terminal.Handle
---@return Terminal.Handle
local function successor(handle)
  local newer = handle.replaced_by
  while newer do
    handle, newer = newer, newer.replaced_by
  end
  return handle
end

---@internal
--- Deliver one queued text, now that its turn has come. The terminal was fixed by the call: whatever
--- the editor shows by now, the text goes to it, or to the pane that took the place of one that was
--- gone. Nothing is typed, and nothing opened, for a terminal that was closed meanwhile.
---@param item Terminal.QueuedText
---@param done fun() Lets the next delivery start
---@return nil
local function deliver_queued(item, done)
  ---@param handle Terminal.Handle
  ---@param ok boolean
  ---@param err string|nil
  local function over(handle, ok, err)
    done()
    item.report(handle, ok, err)
  end

  ---@param handle Terminal.Handle
  local function type_into(handle)
    local owner = backend_of(handle)
    local start = handle == item.handle and item.start or nil
    if not start and owner.prepare_send then
      local perr
      start, perr = owner.prepare_send(handle, item.payload)
      if not start then
        return over(handle, false, perr)
      end
    end
    if not start then
      return over(handle, owner.send(handle, item.payload))
    end
    start(function(ok, err)
      over(handle, ok, err)
    end)
  end

  ---@param gone Terminal.Handle Its pane does not exist any more
  local function reopen(gone)
    state.queued[gone.id] = gone -- `open_impl` links it to the new one: the other texts follow
    -- never with focus: the user is somewhere else by now
    -- (every text that waited was meant for the program that is gone, one without Enter too: a later one
    -- would run it)
    local target =
      vim.tbl_extend("force", item.target, { focus = false, refuse_successor = not item.for_shell })
    local known = { handle = gone, where = { visible = false, focused = false } }
    local handle, err = open_impl(target, known, item.at)
    if not handle then
      -- The others that wait for it are not tried one by one: each start would block again.
      gone.lost = err == ENDED_PROGRAM and err
        or ("the pane was gone and could not be opened again, the text was not sent (%s)"):format(
          err or "unknown reason"
        )
      return over(gone, false, gone.lost)
    end
    type_into(handle)
  end

  local function attempt()
    local handle = successor(item.handle)
    if handle.lost then
      return over(handle, false, handle.lost)
    end
    local current = state.registry:get(handle.id)
    if current ~= handle then
      if handle.gone and current == nil then
        return reopen(handle) -- (`list` saw that the pane is gone and dropped it)
      end
      return over(handle, false, "the terminal was closed before the text could be sent")
    end
    local owner = backend_of(handle)
    if not (item.ask and owner.probe_async) then
      return type_into(handle)
    end
    ---@param there boolean|nil
    local function answered(there)
      if successor(item.handle) ~= handle or state.registry:get(handle.id) ~= handle then
        return attempt() -- closed or replaced while the multiplexer was asked
      end
      if there == false then
        return reopen(handle)
      end
      type_into(handle) -- there, or the multiplexer cannot say: it is not replaced on a guess
    end
    owner.probe_async(handle, function(there)
      -- Nothing above this callback catches an error, and the queue would stand still for good.
      local ok, err = pcall(answered, there)
      if not ok then
        over(handle, false, tostring(err))
      end
    end)
  end

  attempt()
end

---@internal
--- `send` with the target already resolved.
---@param text string
---@param opts Terminal.SendOpts
---@param at Terminal.Resolved
---@param known? Terminal.OpenKnown The caller has probed the terminal already
---@param for_shell? boolean The text is a command line for a shell (`run` without `direct`)
---@return boolean sent
---@return string|nil err
local function send_impl(text, opts, at, known, for_shell)
  local target = vim.tbl_extend("keep", { name = at.name }, opts)
  if opts.focus == nil then
    target.focus = false
  end
  -- A pane that is known already is not asked about here: the queue does that, without blocking.
  local handle ---@type Terminal.Handle|nil
  local ask = false
  if target.focus == false and not known then
    local existing = find_live(at.root, at.name)
    if existing and backend_of(existing).probe_async then
      handle, ask = existing, true
    end
  end
  if not handle then
    -- A text with Enter is meant for what runs there. After a program started with `direct` that would
    -- be a new shell, which would run it.
    if not for_shell and (opts.newline or text:find("[\r\n]")) then
      local last = state.registry:find(at.root, at.name)
      if last and last.rerun and last.exited then
        local msg = ("terminal '%s': %s"):format(at.name, ENDED_PROGRAM)
        fail(msg)
        return false, msg
      end
      target.refuse_successor = true
    end
    local err
    handle, err = open_impl(target, known, at)
    if not handle then
      if err == ENDED_PROGRAM then
        err = ("terminal '%s': %s"):format(at.name, err)
        fail(err)
      end
      return false, err
    end
  end
  local payload = text
  local is_windows = require("lib.nvim.cross.platform.is_windows")()
  if is_windows then
    -- Enter is CR there: cmd.exe drops an LF, so `a\nb` would run as the one command `ab`.
    payload = payload:gsub("\r?\n", "\r")
  end
  if opts.newline then
    payload = payload .. (is_windows and "\r" or "\n")
  end
  ---@param to Terminal.Handle The one it was typed into, or was meant for
  ---@param ok boolean
  ---@param serr string|nil
  local function delivered(to, ok, serr)
    if not ok then
      fail(("terminal '%s': %s"):format(to.name, serr or "cannot send"))
    elseif opts.newline or text:find("[\r\n]$") then
      require("terminal.events").fire("TerminalCommandPost", {
        name = to.name,
        backend = to.backend,
        command = (text:gsub("[\r\n]+$", "")),
        direct = false,
      })
    end
  end

  local queue = require("terminal.core.send_queue")
  local owner = backend_of(handle)
  -- A native terminal takes the text at once; only one that took the place of a pane goes behind what
  -- still waits for that pane.
  if not owner.prepare_send and (queue.idle() or state.queued[handle.id] ~= handle) then
    local ok, serr = owner.send(handle, payload)
    delivered(handle, ok, serr)
    return ok, serr
  end
  -- A multiplexer pane: a process per delivery, so it is queued and not waited for.
  local start
  if owner.prepare_send then
    local perr
    start, perr = owner.prepare_send(handle, payload)
    if not start then
      delivered(handle, false, perr)
      return false, perr
    end
  end
  ---@type Terminal.QueuedText
  local item = {
    handle = handle,
    payload = payload,
    start = start,
    -- What was just opened or asked about needs no second question, unless it has to wait.
    ask = ask or not queue.idle(),
    target = target,
    at = at,
    for_shell = for_shell,
    report = delivered,
  }
  state.queued[handle.id] = handle
  queue.push(function(done)
    deliver_queued(item, done)
  end)
  return true, nil
end

---@internal
--- The target of a terminal that is already known, whatever project the editor is in by then: a
--- picker, a prompt or a cheatsheet answers from a window of its own, and there the name alone would
--- be looked up in the project of the working directory -- another terminal, or a new one.
---@param root string
---@param name string
---@return Terminal.Resolved
local function known_target(root, name)
  local handle = state.registry:find(root, name)
  return { name = name, cwd = handle and handle.cwd or root, root = root }
end

--- Pick one of this project's terminals: open it, close it or send it a line (a picker of the lib.nvim
--- kit, `vim.ui.select` without it). `:Terminal list`.
---@param opts? Terminal.PickerOpts
---@return boolean listed # false: there is no terminal to pick
function M.pick(opts)
  backend()
  local _, project = context.resolve(config.get("cwd"), state.deps)
  return require("terminal.picker").open({
    list = function(all)
      M.list(true) -- (prunes what is gone)
      return state.registry:list(not all and project or nil)
    end,
    open = function(target)
      return open_impl({ name = target.name }, nil, known_target(target.root, target.name))
    end,
    close = function(target)
      return close_impl(known_target(target.root, target.name))
    end,
    send = function(text, target)
      -- The prompt was answered later: the line was meant for what ran in the picked terminal, and a
      -- new shell in place of a closed one would run it.
      if not state.registry:find(target.root, target.name) then
        local msg = ("terminal '%s': it was closed meanwhile, the text was not sent"):format(
          target.name
        )
        fail(msg)
        return false, msg
      end
      return send_impl(text, { newline = target.newline }, known_target(target.root, target.name))
    end,
  }, opts)
end

--- Show the cheatsheet of the shell the cursor's terminal runs (the configured shell outside a
--- terminal; `common` for a multiplexer pane, whose shell is not known). `opts.shell` forces a sheet
--- ("powershell", "bash", ...). A float at the right edge of the editor: `]]` / `[[` turn the page, `/`
--- searches every section, `<CR>` types the command on the line into the terminal (no Enter), `q`
--- closes. `:Terminal cheat`. Called while the window is open (also by its own key), it closes it.
---@param opts? { shell?: string }
---@return boolean shown # true also for the call that closes the window
function M.cheatsheet(opts)
  opts = opts or {}
  local open_window = require("terminal.cheatsheet.ui").active()
  if open_window then
    open_window.close()
    return true
  end
  backend()
  local sheets = require("terminal.cheatsheet")
  local cfg = config.get("cheatsheet")
  local current_buf = vim.api.nvim_get_current_buf()
  ---@type Terminal.Handle|nil
  local from
  for _, h in ipairs(state.registry:list()) do
    if h.bufnr == current_buf then
      from = h
      break
    end
  end
  local key = require("terminal.cheatsheet.detect").key_for({
    explicit = opts.shell or cfg.shell,
    backend = from and from.backend,
    cmd = from and from.cmd,
    shell = config.shell_executable(),
  })
  local function load(k)
    return sheets.load(k, cfg)
  end
  local sheet, err = load(key)
  if not sheet then
    fail(err)
    return false
  end
  local was_terminal = vim.api.nvim_get_mode().mode == "t"
  local prev_win = vim.api.nvim_get_current_win()
  if was_terminal then
    vim.cmd("stopinsert")
  end
  local shown = require("terminal.cheatsheet.ui").open(sheet, {
    load = load,
    names = function()
      return sheets.names(cfg)
    end,
    type_line = function(text)
      if from then
        send_impl(text, {}, known_target(from.root, from.name))
      else
        M.send(text)
      end
    end,
    prev_win = prev_win,
    was_terminal = was_terminal,
    zindex = (config.get("float.zindex") or 50) + 10,
    notify = function(msg, level)
      if level == vim.log.levels.WARN then
        notify.warn(msg)
      else
        notify.info(msg)
      end
    end,
  })
  return shown ~= nil
end

--- Send text to a terminal as typed input. Nothing is executed unless `newline` is true (or the
--- text itself ends in a line ending). The terminal is created when it does not exist yet.
---
--- For a multiplexer pane (`wezterm`, `tmux`) the text is delivered in the background: `true` means it
--- is queued, deliveries keep the order of the calls, and one that fails is reported as a notification.
--- A pane that is known already is not waited for (unless `focus = true`): whether it is still there is
--- asked in the background too, and one that is gone is opened again before the text is typed. A first
--- `send`, which opens the pane, and one with `focus = true` wait for the multiplexer.
---@param text string
---@param opts? Terminal.SendOpts
---@return boolean sent
---@return string|nil err
function M.send(text, opts)
  if type(text) ~= "string" then
    local msg = "send: text must be a string"
    fail(msg)
    return false, msg
  end
  if opts ~= nil and type(opts) ~= "table" then
    local msg = ("send: opts must be a table, got %s"):format(type(opts))
    fail(msg)
    return false, msg
  end
  opts = opts or {}
  backend()
  -- no name, no count (0 is what `vim.v.count` is without one), no folder: the run terminal
  local at, rerr = resolved(opts, config.get("run.name"))
  if not at then
    fail(rerr)
    return false, rerr
  end
  return send_impl(text, opts, at)
end

---@internal
--- The quoting family for words typed into terminal `name`. A native terminal runs the configured
--- shell (or Neovim's 'shell'); so does a multiplexer pane when `shell` is configured. Without
--- one the pane runs the *multiplexer's* default shell -- unknown here, and not necessarily the
--- shell Neovim uses -- so only words that mean the same in every shell are accepted
--- ("portable"); anything else is refused instead of quoted for the wrong shell.
---@param at Terminal.Resolved
---@param default Terminal.Backend
---@return Lib.ShellKind
local function line_shell_kind(at, default)
  local existing = find_live(at.root, at.name)
  local owner = existing and existing.backend or default.name
  if config.shell_command() ~= nil or owner == "native" then
    return require("lib.nvim.cross.shell_quote").shell_kind(config.shell_executable())
  end
  return "portable"
end

---@internal
--- `run` with `direct = true`: the command IS the job.
---@param b Terminal.Backend
---@param cmd string[]
---@param opts Terminal.RunOpts
---@param at Terminal.Resolved
---@return boolean started
---@return string|nil err
---@return Terminal.Handle|nil handle
local function run_direct(b, cmd, opts, at)
  local name, cwd, root = at.name, at.cwd, at.root
  if not CLOSE_MODES[opts.close or "never"] then
    local msg = ("run: close must be always, success or never, got %s"):format(tostring(opts.close))
    fail(msg)
    return false, msg
  end
  if opts.session ~= nil and type(opts.session) ~= "boolean" then
    local msg = ("run: session must be a boolean, got %s"):format(type(opts.session))
    fail(msg)
    return false, msg
  end
  local focus = opts.focus ~= false
  -- A throwing user callback is reported, not swallowed (and never takes the terminal with it).
  local on_exit = opts.on_exit
  local spec = build_spec(name, opts.cwd or cwd, root, {
    layout = opts.layout,
    start_insert = focus and opts.start_insert ~= false,
    focus = focus,
    on_exit_cb = function(code)
      local events = require("terminal.events")
      events.fire("TerminalExitPost", {
        name = name,
        backend = b.name,
        command = events.text(cmd),
        exit_code = code,
      })
      if on_exit then
        local ok, e = pcall(on_exit, code)
        if not ok then
          fail(("run: on_exit failed: %s"):format(tostring(e)))
        end
      end
    end,
  })
  spec.cmd = cmd
  -- The exit handling and window, kept on the handle: a saved session (and a pin that has to
  -- start the native terminal again) starts the command with the same ones.
  with_rerun(spec, { close = opts.close, title = opts.title, float = opts.float, env = opts.env })
  if opts.session == false then
    spec.session = false
  end
  -- What the backend is known to refuse (an `env` a multiplexer pane cannot take, a layout it
  -- does not know) is found out BEFORE the earlier terminal of the name is closed: such a run
  -- changes nothing instead of leaving the name without any terminal.
  if b.preflight then
    local ok, refused = b.preflight(spec)
    if not ok then
      local msg = refused or "cannot start"
      fail(("terminal '%s': %s"):format(name, msg))
      return false, msg
    end
  end
  local old = state.registry:find(root, name)
  spec.number = at.number
  take_over(spec, old)
  if old then
    local closed, cerr = vacate(old)
    if not closed then
      -- The earlier terminal is still there (a pane that could not be killed): starting another
      -- under the same name would orphan it.
      local msg = ("terminal '%s': cannot replace the earlier one: %s"):format(
        name,
        cerr or "cannot close"
      )
      fail(msg)
      return false, msg
    end
  end
  local previous = vim.api.nvim_get_current_win()
  local handle, err = b.spawn(spec)
  if not handle then
    fail(("terminal '%s': %s"):format(name, err or "cannot start"))
    return false, err
  end
  if focus then
    state.registry:touch(handle)
  elseif vim.api.nvim_win_is_valid(previous) then
    vim.api.nvim_set_current_win(previous)
  end
  local events = require("terminal.events")
  events.fire("TerminalCommandPost", {
    name = handle.name,
    backend = handle.backend,
    command = events.text(cmd),
    direct = true,
  })
  if opts.on_open then
    local ok, e = pcall(opts.on_open, handle)
    if not ok then
      fail(("run: on_open failed: %s"):format(tostring(e)))
    end
  end
  return true, nil, handle
end

---@internal
--- Whether the terminal `at` names is taken by the command of a `run` with `direct`. There is no shell
--- in it that would run a line: the text would be input of that program. A native job is over when it
--- has exited; a pane reports no exit, there the command counts as running while the pane exists (and
--- while the multiplexer cannot say).
---@param at Terminal.Resolved
---@return boolean taken
---@return Terminal.OpenKnown|nil known # What was learned, so that a multiplexer is asked once
local function taken_by_direct(at)
  local handle = find_live(at.root, at.name)
  if not (handle and handle.rerun) then
    return false, nil
  end
  if handle.backend == "native" then
    return true, nil
  end
  local where = probe(backend_of(handle), handle)
  if where and not where.visible then
    return false, { handle = handle, where = where }
  end
  return true, nil
end

---@internal
--- `run` without `direct`: a line typed into the terminal's shell.
---@param b Terminal.Backend
---@param cmd string|string[]
---@param opts Terminal.RunOpts
---@param at Terminal.Resolved
---@return boolean started
---@return string|nil err
local function run_line(b, cmd, opts, at)
  ---@type string|nil
  local line
  if type(cmd) == "table" then
    local qerr
    line, qerr = require("lib.nvim.cross.shell_quote").argv_to_line(cmd, line_shell_kind(at, b))
    if not line then
      local err = "run: " .. (qerr or "cannot quote the command")
      fail(err)
      return false, err
    end
  elseif type(cmd) == "string" and cmd ~= "" then
    line = cmd
  else
    local err = "run: empty command"
    fail(err)
    return false, err
  end
  local taken, known = taken_by_direct(at)
  if taken then
    local err = (
      "run: a command started with `direct` is still running in terminal '%s' and would get the line as "
      .. "its input: use another name, close the terminal, or `send` to type into the program"
    ):format(at.name)
    fail(err)
    return false, err
  end
  return send_impl(line, vim.tbl_extend("force", opts, { newline = true }), at, known, true)
end

--- Run a command in a terminal.
---
--- * A **string** is typed as one shell line, exactly as given: that is the caller's own text.
--- * A **list** is an argv: every word is quoted for the terminal's shell, so file names with
---   spaces, quotes or `$(...)` stay data.
---   Neither is typed into a terminal whose `direct` command is still running: refused, use another
---   name. (`send` types into whatever runs there.)
--- * With `direct = true` the command *is* the job (no shell in between), `on_exit(code)` reports
---   its exit code, and an earlier terminal of the same name is replaced.
---@param cmd string|string[]
---@param opts? Terminal.RunOpts
---@return boolean started
---@return string|nil err
---@return Terminal.Handle|nil handle # Only with `direct`
function M.run(cmd, opts)
  if opts ~= nil and type(opts) ~= "table" then
    local msg = ("run: opts must be a table, got %s"):format(type(opts))
    fail(msg)
    return false, msg
  end
  opts = opts or {}
  local b = backend()
  -- no name, no count (0 is what `vim.v.count` is without one), no folder: the run terminal
  local at, rerr = resolved(opts, config.get("run.name"))
  if not at then
    fail(rerr)
    return false, rerr
  end
  if opts.direct then
    -- Counted past a hole (`{ "git", "clean", nil, "--dry-run" }`): `#` and `ipairs` stop at it,
    -- and the words behind it would be dropped without a sound.
    local count = require("lib.nvim.cross.shell_quote").arg_count(cmd)
    if count == 0 then
      local err = "run: `direct` needs a non-empty argv list"
      fail(err)
      return false, err
    end
    ---@cast cmd string[]
    for i = 1, count do
      local word = cmd[i]
      -- The program (word 1) needs a name; an argument may be empty (`rg "" file`).
      if type(word) ~= "string" or (i == 1 and word == "") or word:find("\0", 1, true) then
        local err = (
          i == 1 and "run: the program (argument 1) must be a non-empty string without a NUL byte"
          or "run: argument %d must be a string without a NUL byte"
        ):format(i)
        fail(err)
        return false, err
      end
    end
    return run_direct(b, cmd, opts, at)
  end
  return run_line(b, cmd, opts, at)
end

--- Move to the window in direction `dir` (h, j, k, l); at Neovim's edge the multiplexer around
--- it is asked to focus the neighbouring pane (`navigate.handoff`). A floating window never
--- hands off. Raises on a direction that is not h, j, k or l, or on a count that is not a number
--- from 0 up (a programmer error).
---@param dir Terminal.Direction
---@param count? integer Windows to move (default 1)
---@return "moved"|"float"|"edge"
function M.navigate(dir, count)
  if not state.ready then
    M.setup()
  end
  return require("terminal.navigate").go(dir, count)
end

--- Move a native terminal into the multiplexer so it outlives Neovim. See `terminal.pin`.
---@param target? Terminal.Target
---@param opts? Terminal.PinOpts
---@return boolean pinned
---@return string|nil err
---@return Terminal.Handle|nil handle
function M.pin(target, opts)
  return require("terminal.pin").run(host, target, opts)
end

--- Show a multiplexer terminal's screen in a read-only buffer (a *view*, not a transfer). See
--- `terminal.adopt`.
---@param target? Terminal.Target
---@return integer|nil bufnr
---@return string|nil err
function M.adopt(target)
  return require("terminal.adopt").run(host, target)
end

--- Open what a native terminal printed (also one whose command has ended) in the reading copy of
--- casedesk.nvim (`:Log view`). Needs casedesk.nvim; without it the call reports that. See `terminal.output`.
---@param target? Terminal.Target
---@return string|nil path The temporary log file the reading copy was opened on
---@return string|nil err
function M.output(target)
  return require("terminal.output").run(host, target)
end

--- Take down what this plugin started and still holds: the `adopt` views (timers stopped, buffers
--- wiped), the native terminals (job stopped, windows and buffers removed) and the status export
--- (what was published to tmux is removed again, and the export stays off until the next
--- `setup()`). Terminals that live in a multiplexer pane stay on
--- purpose: they are meant to outlive Neovim. Keymaps, commands and autocommands stay too; `setup()`
--- replaces them. Safe to call twice.
---@return { views: integer, closed: integer, failed: string[] } result
function M.teardown()
  local result = { views = 0, closed = 0, failed = {} }
  if not state.ready then
    return result -- never set up: nothing was started
  end
  for _, handle in ipairs(state.registry:list()) do
    if handle.backend == "native" then
      local ok, err = backend_of(handle).close(handle)
      if ok then
        result.closed = result.closed + 1
      else
        result.failed[#result.failed + 1] = ("terminal '%s': %s"):format(
          handle.name,
          err or "cannot close"
        )
      end
    end
  end
  -- The views go last: closing a window changes the layout, and on Windows a job must not be
  -- stopped right after that (see `LAYOUT_SETTLE_MS` in the native backend).
  -- `adopt` is loaded only when something was adopted: nothing to end if it never was
  local adopt = package.loaded["terminal.adopt"]
  if adopt then
    result.views = adopt.close_all()
  end
  require("terminal.status").stop()
  return result
end

--- Read-only snapshot of what is going on, for health checks and bug reports.
---@return { ready: boolean, backend?: string, terminals: integer }
function M.status()
  return {
    ready = state.ready,
    backend = state.backend and state.backend.name or nil,
    terminals = state.registry:count(),
  }
end

return M
