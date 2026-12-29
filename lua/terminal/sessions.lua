---@module 'terminal.sessions'
--- Terminals follow a session of sessions.nvim: the definitions (name, layout, directory and, for a
--- `run` with `direct`, the command with its `close`, `title` and `float`) are written next to the
--- session file when it is saved and
--- reopened when it is loaded. No process is saved: a reopened terminal is a fresh shell (or a fresh
--- start of the command) in the directory it was started in, and it comes back hidden, so `toggle`
--- shows it.
---
--- The coupling is `User` events and nothing else: sessions.nvim fires `SessionsSavePost` /
--- `SessionsLoadPost` (`ev.data = { name, path, tab, root?, root_remap? }`), `SessionsRenamePost`
--- (`{ old_name, old_path, name, path }`) and `SessionsDeletePost` (`{ name, path }`), this module
--- listens. Neither plugin requires the other. Tab snapshots carry no terminals.
---
--- The directories follow the session file's portability: with `root` (sessions.nvim's
--- `relative_paths`) a directory below it is written relative to it and resolved against the root
--- of the load; `root_remap` translates the absolute ones on load. A sidecar written without them
--- (absolute directories) loads as before.
---
--- The sidecar `.<session>.terminals.json` sits beside the session file, like sessions.nvim's own
--- `.<session>.meta.json` and `.<session>.bufs.json`. Only the project's native terminals are
--- written: a multiplexer pane outlives Neovim and needs no restoring. A terminal started by `run`
--- with `session = false` is not written either.
---@see terminal.pin

local M = {}

local GROUP = "terminal.sessions"

---@class Terminal.SessionDef
---@field name string
---@field layout Terminal.Layout
---@field number? integer Its number in the project (absent in a file of an earlier version)
---@field cwd? string
---@field cmd? string[] The argv of a `run` with `direct`; nil: a shell
---@field close? "always"|"success"|"never" With `cmd`: what `run` was given for the job's end
---@field title? string With `cmd`: the window title `run` was given
---@field float? table With `cmd`: the `float` overrides `run` was given

--- What a `SessionsSavePost` / `SessionsLoadPost` says about where the session's paths are anchored.
---@class Terminal.SessionsAnchor
---@field root? string The directory the session's paths are relative to (sessions.nvim `relative_paths`)
---@field root_remap? table<string, string> Old-root -> new-root prefixes to translate on load

--- The placeholder for the session root in a sidecar, the one sessions.nvim writes into the session.
M.PLACEHOLDER = "{{SESSION_ROOT}}"

--- `path` with a leading `~` (alone or before a slash) spelled as the home directory; anything
--- else as it is. The sidecar stores directories absolute, so a `root_remap` written as `~/...`
--- (as sessions.nvim accepts it for the session file) has to match that spelling.
---@param path string
---@return string
local function expand_home(path)
  if path ~= "~" and not path:find("^~[/\\]") then
    return path
  end
  local home = vim.fs.normalize(vim.fn.expand("~")):gsub("/+$", "")
  local rest = path:sub(2):gsub("\\", "/")
  return home .. rest
end

--- The anchor of an event's `data`, reduced to what is safe to use. A `root_remap` key or value
--- in `~` form is spelled out as the home directory (the key is kept as written, too); an
--- explicit key for the spelled-out path wins.
---@param data table
---@return Terminal.SessionsAnchor
function M.anchor(data)
  local remap, spelled_keys
  if type(data.root_remap) == "table" then
    for old_root, new_root in pairs(data.root_remap) do
      if type(old_root) == "string" and old_root ~= "" and type(new_root) == "string" then
        remap = remap or {}
        new_root = expand_home(new_root)
        remap[old_root] = new_root
        local spelled = expand_home(old_root)
        if spelled ~= old_root then
          spelled_keys = spelled_keys or {}
          spelled_keys[spelled] = new_root
        end
      end
    end
  end
  for key, new_root in pairs(spelled_keys or {}) do
    if remap[key] == nil then
      remap[key] = new_root
    end
  end
  return {
    root = (type(data.root) == "string" and data.root ~= "") and data.root or nil,
    root_remap = remap,
  }
end

---@internal
--- A directory in slashes. A `$NAME` in it is a name on disk, not a variable.
---@param path string
---@return string
local function slashes(path)
  return vim.fs.normalize(path, { expand_env = false })
end

--- `cwd` as a sidecar stores it: below `anchor.root` relative to it (`{{SESSION_ROOT}}/...`),
--- otherwise as it is.
---@param cwd string
---@param anchor? Terminal.SessionsAnchor
---@return string
function M.portable_cwd(cwd, anchor)
  if not (anchor and anchor.root) then
    return cwd
  end
  return require("lib.nvim.fs.portable").make(
    slashes(cwd),
    { { path = slashes(anchor.root), placeholder = M.PLACEHOLDER } }
  )
end

--- A stored `cwd` for this machine: the placeholder becomes `anchor.root` (the working directory
--- when the event names none: sessions.nvim re-anchors a session there too), then the
--- `root_remap` prefixes are translated. An absolute directory without a remap stays as it is.
---@param cwd string
---@param anchor? Terminal.SessionsAnchor
---@return string
function M.resolve_cwd(cwd, anchor)
  local remap = anchor and anchor.root_remap
  if not cwd:find(M.PLACEHOLDER, 1, true) and not remap then
    return cwd
  end
  local root = (anchor and anchor.root) or vim.fn.getcwd()
  return require("lib.nvim.fs.portable").resolve(
    cwd,
    { { path = slashes(root), placeholder = M.PLACEHOLDER } },
    { remap = remap }
  )
end

---@internal
--- Run `fn` for the project a session is about: the one of its directory. The facade goes by the file
--- under the cursor first, and at a save (often on leaving Neovim) that can be a file of any project.
---@generic T
---@param anchor? Terminal.SessionsAnchor
---@param fn fun(): T, any
---@return T
---@return any
local function in_session_project(anchor, fn)
  return require("terminal.core.context").at((anchor and anchor.root) or vim.fn.getcwd(), fn)
end

--- The facade functions this module needs; specs hand in a double.
---@class Terminal.SessionsApi
---@field list fun(all?: boolean): Terminal.Handle[]
---@field open fun(target: Terminal.Target): Terminal.Handle|nil, string|nil
---@field hide fun(target: Terminal.Target): boolean, string|nil
---@field in_project? fun(dir: string): boolean Default `M.in_project`
---@field run fun(cmd: string|string[], opts: Terminal.RunOpts): boolean|nil, string|nil

--- Where the definitions of the session file `path` are kept.
---@param path string
---@return string
function M.sidecar_path(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  local base = vim.fn.fnamemodify(path, ":t:r")
  return dir .. "/." .. base .. ".terminals.json"
end

---@internal
---@param v any
---@return boolean
local function argv_ok(v)
  if type(v) ~= "table" or #v == 0 then
    return false
  end
  for _, word in ipairs(v) do
    if type(word) ~= "string" then
      return false
    end
  end
  return true
end

---@internal
local CLOSE = { always = true, success = true, never = true }

--- The `close`, `title` and `float` of a `run` with `direct` (`Terminal.RunRecord`), reduced to
--- what a sidecar may hold and a restore may hand back to `run`: an unknown close mode, a title
--- that is not a string or has control characters, and every `float` key the configuration would
--- refuse are left out. Used both for what a handle carries (a caller's table may hold anything)
--- and for what a sidecar says (untrusted: a shared or cloned session directory).
---@param rec any
---@param into table Gets `close`, `title`, `float`
---@return table into
function M.run_fields(rec, into)
  if type(rec) ~= "table" then
    return into
  end
  if CLOSE[rec.close] then
    into.close = rec.close
  end
  if type(rec.title) == "string" and not rec.title:find("%c") then
    into.title = rec.title
  end
  if type(rec.float) == "table" and not vim.islist(rec.float) then
    local _, clean = require("terminal.config").validate(
      require("terminal.config.DEFAULTS").float,
      rec.float,
      "float"
    )
    if next(clean) ~= nil then
      into.float = clean
    end
  end
  return into
end

---@internal
--- A number a file may give a terminal; one above the largest is left out like any other wrong value.
---@param v any
---@return integer|nil
local function number_ok(v)
  local max = require("terminal.core.registry").MAX_NUMBER
  if type(v) == "number" and v >= 1 and v <= max and v % 1 == 0 then
    return v
  end
  return nil
end

--- What a file may say, reduced to what is safe to act on: a malformed entry is dropped, never
--- repaired.
---@param decoded any
---@return Terminal.SessionDef[]
function M.validate(decoded)
  local out = {}
  if type(decoded) ~= "table" or type(decoded.terminals) ~= "table" then
    return out
  end
  local layouts = require("terminal.backends").LAYOUTS
  local seen = {}
  for _, d in ipairs(decoded.terminals) do
    if
      type(d) == "table"
      and type(d.name) == "string"
      and d.name ~= ""
      -- (Vimscript functions raise on a NUL; no terminal and no directory has one in its name)
      and not d.name:find("%z")
      and not (type(d.cwd) == "string" and d.cwd:find("%z"))
      and not seen[d.name]
      and vim.list_contains(layouts, d.layout)
    then
      seen[d.name] = true
      local def = {
        name = d.name,
        layout = d.layout,
        number = number_ok(d.number),
        cwd = type(d.cwd) == "string" and d.cwd or nil,
        cmd = argv_ok(d.cmd) and d.cmd or nil,
      }
      out[#out + 1] = def.cmd and M.run_fields(d, def) or def
    end
  end
  return out
end

--- The definitions of this project's live native terminals, in creation order. A terminal started
--- by `run` with `session = false` is left out: its caller sets it up in `on_open`, which a restore
--- cannot repeat.
---@param api Terminal.SessionsApi
---@return Terminal.SessionDef[]
function M.snapshot(api)
  local defs = {}
  -- A configured `shell` given as an argv is every terminal's job, not a command of its own.
  local shell = require("terminal.config").shell_command()
  for _, h in ipairs(api.list()) do
    if h.backend == "native" and not h.exited and not h.disposed and h.session ~= false then
      local is_command = type(h.cmd) == "table" and not vim.deep_equal(h.cmd, shell)
      local def = {
        name = h.name,
        layout = h.layout,
        number = h.number,
        cwd = h.cwd,
        cmd = is_command and h.cmd or nil,
      }
      defs[#defs + 1] = is_command and M.run_fields(h.rerun, def) or def
    end
  end
  return defs
end

--- Definitions a load did not bring back (skipped by the prompt, a failed start, or a command
--- replaced by a plain shell), by session file. A save writes the live terminals, so without this
--- the next save (autosave, leaving Neovim) would delete what this machine could not or did not
--- want to restore now, and the session would lose it for good.
---@type table<string, Terminal.SessionDef[]>
local kept = {}

--- The names of this project's live native terminals that `run` kept out of the session
--- (`session = false`).
---@param api Terminal.SessionsApi
---@return table<string, true>
function M.opted_out(api)
  local names = {}
  for _, h in ipairs(api.list()) do
    if h.backend == "native" and not h.exited and not h.disposed and h.session == false then
      names[h.name] = true
    end
  end
  return names
end

--- The live terminals plus the definitions a load left behind. A live terminal of the same name
--- wins, except that it takes over the saved command when it was only opened as a plain shell.
--- A live terminal kept out of the session (`opted_out`) wins too: a definition of its name saved
--- before is dropped, not written again.
---@param live Terminal.SessionDef[]
---@param left_over Terminal.SessionDef[]|nil
---@param opted_out? table<string, true> Names of live terminals kept out of the session
---@return Terminal.SessionDef[]
function M.merge(live, left_over, opted_out)
  if not left_over or #left_over == 0 then
    return live
  end
  local saved = {}
  for _, def in ipairs(left_over) do
    saved[def.name] = def
  end
  local out, seen = {}, vim.deepcopy(opted_out or {})
  for _, def in ipairs(live) do
    seen[def.name] = true
    local before = saved[def.name]
    out[#out + 1] = (before and before.cmd and not def.cmd) and before or def
  end
  for _, def in ipairs(left_over) do
    if not seen[def.name] then
      out[#out + 1] = def
    end
  end
  return out
end

--- Write the definitions beside the session file; no terminals, no file (a stale one would bring
--- back terminals the session no longer has). A left-over definition whose name a live terminal
--- keeps out of the session is dropped for good, not only while that terminal is open.
---@param api Terminal.SessionsApi
---@param session_path string
---@param anchor? Terminal.SessionsAnchor With a `root`: directories below it are written relative to it
---@return boolean ok
---@return string|nil err
function M.save(api, session_path, anchor)
  local file = M.sidecar_path(session_path)
  local opted_out = M.opted_out(api)
  -- `opted_out` only names live terminals: once the opted-out one is gone (a `close = "always"`
  -- job ended, the user closed it) a definition still in `kept` would be written again. So the
  -- names leave `kept` itself.
  local left_over = kept[session_path]
  if left_over and next(opted_out) ~= nil then
    left_over = vim.tbl_filter(function(def)
      return not opted_out[def.name]
    end, left_over)
    kept[session_path] = #left_over > 0 and left_over or nil
  end
  local defs = M.merge(M.snapshot(api), kept[session_path], opted_out)
  if #defs == 0 then
    os.remove(file)
    return true, nil
  end
  local stored = {}
  for i, def in ipairs(defs) do
    -- (a copy: `kept` holds this machine's directories, the file the portable ones)
    stored[i] = def.cwd and vim.tbl_extend("force", def, { cwd = M.portable_cwd(def.cwd, anchor) })
      or def
  end
  return require("lib.nvim.fs.json").write(file, { version = 1, terminals = stored })
end

--- A session was renamed: the sidecar goes with it. An existing sidecar of the new name is a
--- leftover of an earlier session of that name and is removed first; no old sidecar, nothing to move.
---@param old_path string
---@param new_path string
---@return boolean ok
---@return string|nil err
function M.rename(old_path, new_path)
  local old, new = M.sidecar_path(old_path), M.sidecar_path(new_path)
  -- The new name is free as a session, so a sidecar there is an orphan: it goes even when the old
  -- session had no terminals, or loading the renamed session would bring the orphan's back.
  os.remove(new)
  kept[new_path], kept[old_path] = kept[old_path], nil
  if vim.fn.filereadable(old) == 0 then
    return true, nil
  end
  local ok, err = os.rename(old, new)
  if not ok then
    return false, err
  end
  return true, nil
end

--- A session was deleted: its sidecar goes too.
---@param session_path string
---@return nil
function M.delete(session_path)
  kept[session_path] = nil
  os.remove(M.sidecar_path(session_path))
end

--- The definitions saved for the session file `path` (none when there is no sidecar or it is
--- unreadable), with their directories resolved for this machine (`resolve_cwd`).
---@param session_path string
---@param anchor? Terminal.SessionsAnchor
---@return Terminal.SessionDef[]
function M.read(session_path, anchor)
  local file = M.sidecar_path(session_path)
  if vim.fn.filereadable(file) == 0 then
    return {}
  end
  local decoded = require("lib.nvim.fs.json").read(file)
  local defs = M.validate(decoded)
  for _, def in ipairs(defs) do
    if def.cwd then
      def.cwd = M.resolve_cwd(def.cwd, anchor)
    end
  end
  return defs
end

---@internal
--- Text of a sidecar for the confirmation prompt, which exists so the user can see what "Start the
--- commands" would run: a sidecar is untrusted (a shared or cloned session directory), so control
--- characters are spelled out (no newline can scroll the real command away or fake a harmless
--- line) and one entry cannot grow without bound.
---@param s string
---@return string
local function esc(s)
  local function spell(m)
    return (m:gsub(".", function(c)
      return ("\\x%02x"):format(c:byte())
    end))
  end
  -- ASCII control characters, and the Unicode ones that change what is shown or are invisible:
  -- C1 controls and the soft hyphen (U+0080-009F, U+00AD), the Arabic letter mark (U+061C),
  -- zero-width and direction marks (U+200B-200F), line and paragraph separators and bidirectional
  -- embeddings and overrides (U+2028-202E, U+2066-2069), word joiner and invisible operators
  -- (U+2060-2064), the byte order mark / zero width no-break space (U+FEFF) and the tag characters
  -- (U+E0000-E007F, invisible text smuggled into a string). A command can be shown in another order
  -- or with parts missing from what it runs. Written as byte ranges (decimal escapes) so it also
  -- works where Lua has no `\x`.
  local out = s:gsub("%c", spell)
  for _, pattern in ipairs({
    "\194[\128-\159\173]", -- U+0080-009F, U+00AD
    "\216\156", -- U+061C
    "\226\128[\139-\143\168-\174]", -- U+200B-200F, U+2028-202E
    "\226\129[\160-\169]", -- U+2060-2069
    "\239\187\191", -- U+FEFF
    "\243\160[\128\129][\128-\191]", -- U+E0000-E007F
  }) do
    out = out:gsub(pattern, spell)
  end
  if vim.fn.strchars(out) > 120 then
    out = vim.fn.strcharpart(out, 0, 117) .. "..."
  end
  return out
end

---@internal
---@param def Terminal.SessionDef
---@return string
local function describe(def)
  if not def.cmd then
    return esc(def.name)
  end
  local line = ("%s: %s"):format(esc(def.name), esc(table.concat(def.cmd, " ")))
  return def.cwd and ("%s  (in %s)"):format(line, esc(def.cwd)) or line
end

---@class Terminal.SessionsRestored
---@field opened integer
---@field skipped integer Already there: left alone
---@field failed string[]
---@field moved string[] Shells whose saved directory is gone (or another project's now): reopened in the project's directory, as `name: directory (why)`
---@field left_over Terminal.SessionDef[] Not brought back as saved: failed starts, and commands that were opened as plain shells

---@internal
---@param path string
---@return boolean
local function is_dir(path)
  return vim.fn.isdirectory(path) == 1
end

--- Whether a terminal opened for the directory `dir` (`open({ dir })`) would belong to the project
--- the editor is in, the one whose terminals `list()` returns and a save writes.
---@param dir string
---@return boolean
function M.in_project(dir)
  local context = require("terminal.core.context")
  local deps = context.from_editor()
  local _, root = context.resolve(require("terminal.config").get("cwd"), deps)
  local cwd, dir_root = context.resolve_dir(dir, deps)
  return cwd ~= nil and dir_root == root
end

---@internal
--- Open the shell of `def` (not hidden yet) in its saved directory, the way `open({ dir })` does,
--- so a terminal opened for a folder comes back in that folder. When the directory is gone, or now
--- lies in another project (a moved checkout, another machine), the shell opens in the project's
--- directory instead, under the same name, and `why` says so: a session must not lose a terminal,
--- nor put it into a project it was never part of.
---
--- Decided before anything opens: `open({ dir })` into another project could show (or create) a
--- terminal there, and one of the same name the user has open in that project is not ours to touch.
---@param api Terminal.SessionsApi
---@param def Terminal.SessionDef
---@return Terminal.Target|nil target # The target that found it (for `hide`); nil: it failed
---@return string|nil err
---@return string|nil why # Set when it did not come back in its saved directory
local function open_shell(api, def)
  local plain = { name = def.name, layout = def.layout, number = def.number, focus = false }
  local why
  if def.cwd and is_dir(def.cwd) then
    -- The project's list is what the next save writes: a terminal outside it would be gone from
    -- the session after that save.
    if (api.in_project or M.in_project)(def.cwd) then
      local at = {
        name = def.name,
        layout = def.layout,
        number = def.number,
        focus = false,
        dir = def.cwd,
      }
      local handle, err = api.open(at)
      if not handle then
        return nil, err, nil
      end
      return at, nil, nil
    end
    why = "belongs to another project now"
  elseif def.cwd then
    why = "is gone"
  end
  local handle, err = api.open(plain)
  if not handle then
    return nil, err, nil
  end
  return plain, nil, why
end

--- Reopen `defs` (hidden), except the terminals that already exist: loading a session twice, or
--- with a terminal of the same name open, must not duplicate or replace anything.
---
--- Each terminal starts in its saved directory. A shell whose directory is gone opens in the
--- project's directory (`moved`); a command whose directory is gone is not started anywhere else
--- (`failed`, kept for the next save): it may build, clean or delete relative to where it runs.
---
--- `with_commands`: start the saved commands (true), or open those terminals as plain shells
--- (false).
---@param api Terminal.SessionsApi
---@param defs Terminal.SessionDef[]
---@param with_commands boolean
---@return Terminal.SessionsRestored
function M.restore(api, defs, with_commands)
  local result = { opened = 0, skipped = 0, failed = {}, moved = {}, left_over = {} }
  local present = {}
  for _, h in ipairs(api.list()) do
    present[h.name] = true
  end
  for _, def in ipairs(defs) do
    if present[def.name] then
      result.skipped = result.skipped + 1
    else
      local ok, err
      local target = { name = def.name }
      if def.cmd and with_commands then
        if def.cwd and not is_dir(def.cwd) then
          ok, err = false, ("directory %s is gone, the command was not started"):format(def.cwd)
        else
          ok, err = api.run(def.cmd, {
            name = def.name,
            layout = def.layout,
            number = def.number,
            focus = false,
            direct = true,
            cwd = def.cwd,
            close = def.close,
            title = def.title,
            float = def.float,
          })
        end
      else
        local at, why
        at, err, why = open_shell(api, def)
        ok = at ~= nil
        target = at and { name = at.name, dir = at.dir } or target
        if why then
          result.moved[#result.moved + 1] = ("%s: %s (%s)"):format(def.name, def.cwd, why)
        end
      end
      if ok then
        api.hide(target)
        result.opened = result.opened + 1
        if def.cmd and not with_commands then
          result.left_over[#result.left_over + 1] = def
        end
      else
        result.failed[#result.failed + 1] = ("%s: %s"):format(def.name, err or "failed")
        result.left_over[#result.left_over + 1] = def
      end
    end
  end
  return result
end

---@internal
---@param result Terminal.SessionsRestored
local function report(result)
  if #result.failed > 0 then
    require("terminal.notify").warn(
      "sessions: could not reopen " .. table.concat(result.failed, "; ")
    )
  end
  if #result.moved > 0 then
    require("terminal.notify").warn(
      "sessions: reopened in the project's directory: " .. table.concat(result.moved, "; ")
    )
  end
end

---@internal
--- Counts the loads: an answer to the prompt of an earlier one comes too late.
local loads = 0

--- Reopen the terminals saved with the session `path`, asking first when `commands` is "ask" and
--- one of them would start a command: a session file is a recipe, and loading it must not run a
--- failing or surprising command on its own.
---@param api Terminal.SessionsApi
---@param session_path string
---@param commands "ask"|"run"|"never"
---@param select? fun(items: string[], opts: table, on_choice: fun(item: string|nil)) Default `vim.ui.select`
---@param anchor? Terminal.SessionsAnchor Where the stored directories are resolved (`read`)
---@return nil
function M.load(api, session_path, commands, select, anchor)
  loads = loads + 1
  local this_load = loads
  local defs = M.read(session_path, anchor)
  if #defs == 0 then
    return
  end
  local with_cmd = {}
  for _, def in ipairs(defs) do
    if def.cmd then
      with_cmd[#with_cmd + 1] = describe(def)
    end
  end
  ---@param with_commands boolean
  local function bring_back(with_commands)
    local result = in_session_project(anchor, function()
      return M.restore(api, defs, with_commands)
    end)
    kept[session_path] = #result.left_over > 0 and result.left_over or nil
    report(result)
  end
  if #with_cmd == 0 or commands == "run" then
    bring_back(true)
  elseif commands == "never" then
    bring_back(false)
  else
    -- Until the user has answered (or never answers, or skips), nothing was restored: a save in
    -- between must not drop the definitions.
    kept[session_path] = defs
    local start, shells, skip = "Start the commands", "Open plain shells", "Skip the terminals"
    local ask = select or vim.ui.select
    ask({ start, shells, skip }, {
      prompt = "terminal.nvim: this session had terminals with commands:\n  "
        .. table.concat(with_cmd, "\n  "),
    }, function(choice)
      if this_load ~= loads and (choice == start or choice == shells) then
        -- Another session is loaded by now: the editor is in its project, and commands of this one
        -- would start there. The definitions stay kept.
        require("terminal.notify").warn(
          "sessions: another session was loaded meanwhile, the terminals of "
            .. vim.fn.fnamemodify(session_path, ":t:r")
            .. " were not opened"
        )
        return
      end
      if choice == start then
        bring_back(true)
      elseif choice == shells then
        bring_back(false)
      end
    end)
  end
end

--- Listen to sessions.nvim (or anything that fires the same events). Safe to call again.
---@param cfg Terminal.Config
---@param api? Terminal.SessionsApi Default: the facade
---@return nil
function M.setup(cfg, api)
  local group = require("lib.nvim.bindings.autocmd").group(GROUP, true)
  if not cfg.sessions.enable then
    return
  end
  local function facade()
    return api or require("terminal")
  end
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "SessionsSavePost",
    desc = "terminal.nvim: write the terminal definitions beside the session",
    callback = function(ev)
      if type(ev.data) ~= "table" or ev.data.tab or type(ev.data.path) ~= "string" then
        return
      end
      local anchor = M.anchor(ev.data)
      local ok, err = in_session_project(anchor, function()
        return M.save(facade(), ev.data.path, anchor)
      end)
      if not ok then
        require("terminal.notify").warn("sessions: terminals not saved: " .. tostring(err))
      end
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "SessionsLoadPost",
    desc = "terminal.nvim: reopen the terminals saved with the session",
    callback = function(ev)
      if type(ev.data) ~= "table" or ev.data.tab or type(ev.data.path) ~= "string" then
        return
      end
      M.load(
        facade(),
        ev.data.path,
        require("terminal.config").get("sessions.commands"),
        nil,
        M.anchor(ev.data)
      )
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "SessionsRenamePost",
    desc = "terminal.nvim: move the terminal definitions with a renamed session",
    callback = function(ev)
      local d = ev.data
      if type(d) ~= "table" or type(d.old_path) ~= "string" or type(d.path) ~= "string" then
        return
      end
      local ok, err = M.rename(d.old_path, d.path)
      if not ok then
        require("terminal.notify").warn("sessions: terminals not moved: " .. tostring(err))
      end
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "SessionsDeletePost",
    desc = "terminal.nvim: remove the terminal definitions of a deleted session",
    callback = function(ev)
      if type(ev.data) == "table" and type(ev.data.path) == "string" then
        M.delete(ev.data.path)
      end
    end,
  })
end

return M
