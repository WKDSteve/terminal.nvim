---@module 'terminal.bindings.keymaps'
--- Keymaps as named, overridable actions (`lib.nvim.bindings.keymap.register`).
---
--- Every action's default comes from `terminal.config.DEFAULTS.keymaps`; a user moves one with
--- `keymaps = { toggle = "<A-x>" }`, drops one with `toggle = false`, or binds nothing at all
--- with `preset = false`. An action whose default is `false` exists but is unbound until the user
--- gives it a key.
---
--- Two sets: the keys that work everywhere, and the ones between the terminals of a project (`new`,
--- `next`, `prev`, `goto`, `overview`, the `tab_*` ones), which `attach` sets in each terminal of the
--- native backend only.
--- `new` is in both: in Normal mode it works everywhere else too.
---@see terminal.config.DEFAULTS
---@see lib.nvim.bindings.keymap

local DEFAULTS = require("terminal.config.DEFAULTS").keymaps

local M = {}

---@internal
--- `<C-\><C-n>` leaves terminal mode; the double backslash is Lua escaping.
local LEAVE = "<C-\\><C-n>"

---@internal
--- Clear the shell screen without leaving terminal mode: `cls` for cmd.exe and PowerShell,
--- `clear` for everything else. It depends on the shell the terminal runs, not on the OS: Git
--- Bash or WSL on Windows want `clear`.
---@return nil
local function clear_screen()
  local job = vim.bo.channel -- 0, not nil, without a channel
  -- One whose job has ended keeps its channel, and `chansend` raises on it.
  if job <= 0 or vim.fn.jobwait({ job }, 0)[1] ~= -1 then
    return
  end
  local kind =
    require("lib.nvim.cross.shell_quote").shell_kind(require("terminal.config").shell_executable())
  local word = (kind == "cmd" or kind == "powershell") and "cls" or "clear"
  -- Enter is CR on Windows: cmd.exe drops an LF, the word would stay at the prompt and the next
  -- command would be typed behind it.
  local windows = require("lib.nvim.cross.platform.is_windows")()
  -- Whatever is already typed at the prompt goes first: the Enter of the word would run it.
  if windows and word == "cls" then
    -- Esc empties the line of cmd and of PSReadLine. It has to arrive alone, or it is read as
    -- the Alt of the next key.
    vim.fn.chansend(job, "\27")
    vim.defer_fn(function()
      pcall(vim.fn.chansend, job, word .. "\r")
    end, 100)
    return
  end
  -- Ctrl-E Ctrl-U: to the end of the line, then drop it (readline, zsh, fish, the tty)
  local line = "\5\21" .. word
  if windows then
    vim.fn.chansend(job, line .. "\r")
  else
    vim.fn.chansend(job, { line, "" })
  end
end

---@internal
--- Copy the whole terminal buffer, linewise, to the system clipboard (and the unnamed register).
--- The buffer keeps the screen's blank rows below the last output; they are dropped.
---@return nil
local function copy_buffer()
  local buf = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    lines[#lines] = nil
  end
  if #lines == 0 then
    vim.notify("Terminal is empty, nothing copied", vim.log.levels.INFO)
    return
  end
  vim.fn.setreg("+", lines, "V")
  vim.fn.setreg('"', lines, "V")
  vim.notify(("Copied %d line%s of the terminal"):format(#lines, #lines == 1 and "" or "s"))
end

---@internal
--- Window navigation from terminal mode: leave it, then move (and hand off at the edge).
---@param dir Terminal.Direction
---@return fun()
local function from_terminal(dir)
  return function()
    vim.cmd("stopinsert")
    require("terminal").navigate(dir, vim.v.count)
  end
end

---@internal
--- Window navigation from normal mode; a count moves that many windows.
---@param dir Terminal.Direction
---@return fun()
local function from_normal(dir)
  return function()
    require("terminal").navigate(dir, vim.v.count1)
  end
end

---@internal
--- The actions between terminals: in the buffers of this plugin's terminals, nowhere else (only `new`
--- has a global map for Normal mode as well, see `new_outside`).
---@type table<string, true>
local IN_TERMINALS = {
  new = true,
  next = true,
  prev = true,
  ["goto"] = true,
  overview = true,
  tab_new = true,
  tab_close = true,
  tab_help = true,
  tab_new_named = true,
  tab_help_insert = true,
}

---@internal
--- The actions between terminals in the order they are listed, without `goto`, which is one per digit.
---@type string[]
local NAMED = {
  "new",
  "next",
  "prev",
  "overview",
  "tab_new",
  "tab_close",
  "tab_help",
  "tab_new_named",
  "tab_help_insert",
}

---@internal
--- The name these are registered under beside the global ones.
local SURFACE = "terminals"

---@internal
--- The keys of a setting as a list; empty when it is switched off.
---@param value any
---@return string[]
local function as_list(value)
  local out = {}
  for _, lhs in ipairs(type(value) == "table" and value or { value }) do
    if type(lhs) == "string" and lhs ~= "" then
      out[#out + 1] = lhs
    end
  end
  return out
end

---@internal
--- One spelling for a key: `<M-?>` is `<A-?>`.
---@param lhs string
---@return string
local function canonical(lhs)
  return vim.fn.keytrans(vim.keycode(lhs))
end

---@internal
--- The global map on `lhs` in `mode`, nil when there is none. (`maparg` answers with a map of the current
--- buffer first, and a terminal of this plugin has one on the same key.)
---@param mode string
---@param lhs string
---@return table|nil
local function global_map(mode, lhs)
  local leader = vim.g.mapleader or "\\"
  local wanted = canonical((lhs:gsub("<[Ll][Ee][Aa][Dd][Ee][Rr]>", function()
    return leader
  end)))
  for _, map in ipairs(vim.api.nvim_get_keymap(mode)) do
    if canonical(map.lhs) == wanted then
      return map
    end
  end
  return nil
end

---@internal
--- Whether this plugin set the map.
---@param map table
---@return boolean
local function is_own(map)
  return type(map.desc) == "string" and vim.startswith(map.desc, "terminal: ")
end

---@internal
--- The keys of the global actions: canonical key -> action. In a terminal a buffer-local map would cover
--- them, so the actions between terminals leave them alone: who has a key on `cheatsheet` or `toggle`
--- keeps it there.
---@param keymaps table
---@return table<string, string>
local function global_keys(keymaps)
  local out = {}
  for action in pairs(DEFAULTS) do
    if action ~= "preset" and not IN_TERMINALS[action] then
      for _, lhs in ipairs(as_list(keymaps[action])) do
        out[canonical(lhs)] = action
      end
    end
  end
  return out
end

---@internal
--- `value` without the keys a global action has.
---@param value any
---@param global table<string, string>
---@return string[]|false
local function free_of(value, global)
  local out = vim.tbl_filter(function(lhs)
    return global[canonical(lhs)] == nil
  end, as_list(value))
  return #out > 0 and out or false
end

---@internal
--- The keys of `goto` for the digit `n`: every pattern with the digit in it.
---@param pattern any
---@param n integer
---@return string[]|false
local function digit_keys(pattern, n)
  local out = {}
  for _, p in ipairs(type(pattern) == "table" and pattern or { pattern }) do
    if type(p) == "string" and p:find("%d", 1, true) then
      out[#out + 1] = (p:gsub("%%d", tostring(n)))
    end
  end
  return #out > 0 and out or false
end

---@internal
--- The keys `action` has to leave alone: canonical key -> the action that has it. The plain keys (`tab_*`)
--- come last, so a key the user gave to another action between terminals stays with that one.
---@param keymaps table
---@param action string
---@return table<string, string>
local function held(keymaps, action)
  local out = global_keys(keymaps)
  if not vim.startswith(action, "tab_") then
    return out
  end
  local function hold(value, by)
    for _, lhs in ipairs(as_list(value)) do
      local key = canonical(lhs)
      out[key] = out[key] or by
    end
  end
  for _, name in ipairs({ "new", "next", "prev", "overview" }) do
    hold(keymaps[name], name)
  end
  for n = 1, 9 do
    hold(digit_keys(keymaps["goto"], n), "goto")
  end
  -- Among the plain keys of one mode: one the user set wins over a default, else the first in the list has it.
  local function is_set(name)
    return not vim.deep_equal(keymaps[name], DEFAULTS[name])
  end
  local before = true
  for _, name in ipairs(NAMED) do
    if name == action then
      before = false
    elseif
      vim.startswith(name, "tab_")
      and (name == "tab_help_insert") == (action == "tab_help_insert")
      and (is_set(name) and not is_set(action) or is_set(name) == is_set(action) and before)
    then
      hold(keymaps[name], name)
    end
  end
  return out
end

---@internal
--- `value` without the keys that carry a map of somebody else in the buffer `bufnr`.
---@param value string[]|false
---@param bufnr integer
---@param mode string
---@return string[]|false
local function free_in_buffer(value, bufnr, mode)
  local foreign = {}
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
    if not is_own(map) then
      foreign[canonical(map.lhs)] = "user"
    end
  end
  return free_of(value, foreign)
end

---@internal
--- The keys of `new` in Normal mode outside of the terminals: not one a global action has, and not one
--- somebody else has mapped there already.
---@param keymaps table
---@return string[]|false
local function new_outside(keymaps)
  local out = {}
  for _, lhs in ipairs(free_of(keymaps.new, global_keys(keymaps)) or {}) do
    local map = global_map("n", lhs)
    if not map or is_own(map) then
      out[#out + 1] = lhs
    end
  end
  return #out > 0 and out or false
end

---@internal
--- What is wrong with the `goto` setting, nil when nothing is: without `%d` nine numbers would share
--- one key.
---@param pattern any
---@return string|nil
local function goto_problem(pattern)
  if pattern == nil or pattern == false then
    return nil
  end
  for _, p in ipairs(type(pattern) == "table" and pattern or { pattern }) do
    if type(p) ~= "string" or not p:find("%d", 1, true) then
      return ('keymaps.goto must be a pattern with %%d for the digit, like "<A-%%d>", got %s'):format(
        vim.inspect(p)
      )
    end
  end
  return nil
end

---@internal
--- The user's table for one set: `preset` and the actions of that set. A name neither knows stays with
--- the global one, which reports it.
---@param user table|false|nil
---@param in_terminals boolean
---@param bufnr? integer The terminal they are for: a plain key somebody else mapped there stays theirs
---@return table|false
local function part_of(user, in_terminals, bufnr)
  if user == false then
    return false
  end
  local out = {}
  for name, value in pairs(user or {}) do
    if name == "preset" or (IN_TERMINALS[name] or false) == in_terminals then
      out[name] = value
    end
  end
  if in_terminals then
    local global = global_keys(user or {})
    local pattern = out["goto"]
    out["goto"] = nil
    for _, name in ipairs(NAMED) do
      out[name] = free_of(out[name], held(user or {}, name))
      if bufnr and vim.startswith(name, "tab_") then
        out[name] = free_in_buffer(out[name], bufnr, name == "tab_help_insert" and "t" or "n")
      end
    end
    for n = 1, 9 do
      out["goto_" .. n] = free_of(digit_keys(pattern, n) or nil, global)
    end
  end
  return out
end

---@internal
--- Delete this plugin's maps from the buffer `bufnr`: only those that carry its description, a map the
--- user set on the same key stays.
---@param bufnr integer
---@return nil
local function detach(bufnr)
  for _, mode in ipairs({ "n", "t" }) do
    for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
      if is_own(map) then
        pcall(vim.keymap.del, mode, map.lhs, { buffer = bufnr })
      end
    end
  end
end

---@internal
--- Register the actions between terminals; without a buffer they are only made known (what exists, for
--- `:checkhealth` and a cheatsheet).
---@param cfg_keymaps table|false
---@param bufnr integer|nil
---@return nil
local function register_in_terminals(cfg_keymaps, bufnr)
  local terminal = require("terminal")
  local both = { "n", "t" }
  local order = vim.list_slice(NAMED)
  local actions = {
    new = {
      default = DEFAULTS.new,
      mode = both,
      rhs = function()
        terminal.new()
      end,
      desc = "New terminal in this window",
    },
    next = {
      default = DEFAULTS.next,
      mode = both,
      rhs = function()
        terminal.next()
      end,
      desc = "Next terminal of the project",
    },
    prev = {
      default = DEFAULTS.prev,
      mode = both,
      rhs = function()
        terminal.prev()
      end,
      desc = "Previous terminal of the project",
    },
    overview = {
      default = DEFAULTS.overview,
      mode = both,
      rhs = function()
        terminal.overview()
      end,
      desc = "Overview of the project's terminals",
    },
    tab_new = {
      default = DEFAULTS.tab_new,
      mode = "n",
      rhs = function()
        terminal.new()
      end,
      desc = "New terminal in this window",
    },
    tab_close = {
      default = DEFAULTS.tab_close,
      mode = "n",
      rhs = function()
        terminal.close_here()
      end,
      desc = "Close this terminal (asks while it runs)",
    },
    tab_help = {
      default = DEFAULTS.tab_help,
      mode = "n",
      rhs = function()
        terminal.cheatsheet()
      end,
      desc = "Cheatsheet of the shell this terminal runs",
    },
    tab_new_named = {
      default = DEFAULTS.tab_new_named,
      mode = "n",
      rhs = function()
        terminal.new_named()
      end,
      desc = "New terminal in this window, asks for its name",
    },
    tab_help_insert = {
      default = DEFAULTS.tab_help_insert,
      mode = "t",
      rhs = function()
        terminal.cheatsheet()
      end,
      desc = "Cheatsheet of the shell this terminal runs",
    },
  }
  for n = 1, 9 do
    local name = "goto_" .. n
    order[#order + 1] = name
    actions[name] = {
      default = digit_keys(DEFAULTS["goto"], n) or nil,
      mode = both,
      rhs = function()
        terminal.switch(n)
      end,
      desc = ("Go to terminal %d"):format(n),
    }
  end
  require("lib.nvim.bindings.keymap").register(
    "terminal",
    { order = order, actions = actions },
    part_of(cfg_keymaps, true, bufnr),
    { surface = SURFACE, buffer = bufnr, bind = bufnr ~= nil }
  )
end

--- The keys an action has now; none when it is switched off. Not for `goto`, which is a pattern.
---@param action string
---@return string[]
function M.keys_of(action)
  local keymaps = require("terminal.config").get("keymaps")
  if type(keymaps) ~= "table" or keymaps.preset == false then
    return {}
  elseif IN_TERMINALS[action] then
    return free_of(keymaps[action], held(keymaps, action)) or {}
  end
  return as_list(keymaps[action])
end

--- The first key of an action, for the texts that name it.
---@param action string
---@return string|nil
function M.key_of(action)
  return M.keys_of(action)[1]
end

--- The keys of `goto` for the first and the last digit that has one; nil when it is switched off.
---@return string|nil first
---@return string|nil last
function M.goto_keys()
  local keymaps = require("terminal.config").get("keymaps")
  if type(keymaps) ~= "table" or keymaps.preset == false then
    return nil, nil
  end
  local global = global_keys(keymaps)
  local first, last
  for n = 1, 9 do
    local keys = free_of(digit_keys(keymaps["goto"], n) or nil, global)
    if keys then
      first = first or keys[1]
      last = keys[1]
    end
  end
  return first, last
end

--- The keys that another action has and an action between terminals was to get: a global one keeps them, and
--- of those between terminals the plain keys give way.
---@return { lhs: string, by: string, action: string }[]
function M.taken()
  local keymaps = require("terminal.config").get("keymaps")
  local out = {}
  if type(keymaps) ~= "table" or keymaps.preset == false then
    return out
  end
  local function check(action, value)
    local by_key = held(keymaps, action)
    for _, lhs in ipairs(as_list(value)) do
      local by = by_key[canonical(lhs)]
      if by then
        out[#out + 1] = { lhs = lhs, by = by, action = action }
      end
    end
  end
  for _, action in ipairs(NAMED) do
    check(action, keymaps[action])
  end
  for n = 1, 9 do
    check("goto", digit_keys(keymaps["goto"], n) or nil)
  end
  return out
end

--- Set the keys between terminals in the buffer of a terminal.
---@param bufnr integer
---@return nil
function M.attach(bufnr)
  register_in_terminals(require("terminal.config").get("keymaps"), bufnr)
end

---@internal
--- Remove the maps an earlier `setup()` created. `keymap.register` replaces its own record on
--- every call but never deletes a key that has moved or been dropped since, so a re-setup (a config
--- reload) would leave the old keys active. Only a map that still carries this plugin's description
--- is deleted: one the user set on the same key afterwards stays.
---@param keymap table `lib.nvim.bindings.keymap`
---@return nil
local function unbind_previous(keymap)
  for _, entry in ipairs(keymap.registered("terminal")) do
    if entry.name and entry.bound and entry.lhs then
      local modes = type(entry.mode) == "table" and entry.mode or { entry.mode }
      for _, mode in ipairs(modes) do
        local current = global_map(mode, entry.lhs)
        if current and is_own(current) then
          pcall(vim.keymap.del, mode, entry.lhs)
        end
      end
    end
  end
end

--- Register the actions and bind them.
---@param cfg Terminal.Config
---@return nil
function M.setup(cfg)
  local keymap = require("lib.nvim.bindings.keymap")
  local terminal = require("terminal")
  unbind_previous(keymap)

  local wrong = type(cfg.keymaps) == "table" and goto_problem(cfg.keymaps["goto"])
  if wrong then
    require("terminal.notify").warn(wrong)
  end
  register_in_terminals(cfg.keymaps, nil)
  -- (the keys of the repository float are bound when it opens; a wrong name is reported now)
  require("terminal.bindings.repo_keys").register()
  -- The terminals that are open already: what an earlier `setup()` set goes, the new keys come.
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    -- (the overview has the variable too, and keys of its own)
    if
      vim.bo[bufnr].buftype == "terminal"
      and vim.b[bufnr][require("terminal.core.context").BUFFER_VAR]
    then
      detach(bufnr)
      M.attach(bufnr)
    end
  end

  local user = part_of(cfg.keymaps, false)
  if user then
    -- `new` is one of the keys between terminals, and in Normal mode it works outside of them too
    user.new = new_outside(cfg.keymaps --[[@as table]])
  end
  keymap.register("terminal", {
    order = {
      "toggle",
      "new",
      "normal_mode",
      "copy_buffer",
      "clear",
      "window_left",
      "window_down",
      "window_up",
      "window_right",
      "nav_left",
      "nav_down",
      "nav_up",
      "nav_right",
      "cheatsheet",
    },
    actions = {
      toggle = {
        default = DEFAULTS.toggle,
        mode = { "n", "t" },
        rhs = function()
          terminal.toggle({ count = vim.v.count })
        end,
        desc = "Toggle the terminal in use (a count picks terminal N)",
      },
      new = {
        default = DEFAULTS.new,
        mode = "n",
        rhs = function()
          terminal.new()
        end,
        desc = "New terminal",
      },
      normal_mode = {
        default = DEFAULTS.normal_mode,
        mode = "t",
        rhs = LEAVE,
        desc = "Leave terminal mode",
      },
      copy_buffer = {
        default = DEFAULTS.copy_buffer or nil,
        mode = "t",
        rhs = copy_buffer,
        desc = "Copy the whole terminal buffer to the clipboard",
      },
      clear = {
        default = DEFAULTS.clear or nil,
        mode = "t",
        rhs = clear_screen,
        desc = "Clear the terminal screen",
      },
      window_left = {
        default = DEFAULTS.window_left,
        mode = "t",
        rhs = from_terminal("h"),
        desc = "Window left (hands off to the multiplexer at the edge)",
      },
      window_down = {
        default = DEFAULTS.window_down,
        mode = "t",
        rhs = from_terminal("j"),
        desc = "Window down (hands off at the edge)",
      },
      window_up = {
        default = DEFAULTS.window_up,
        mode = "t",
        rhs = from_terminal("k"),
        desc = "Window up (hands off at the edge)",
      },
      window_right = {
        default = DEFAULTS.window_right or nil,
        mode = "t",
        rhs = from_terminal("l"),
        desc = "Window right (hands off at the edge)",
      },
      nav_left = {
        default = DEFAULTS.nav_left or nil,
        mode = "n",
        rhs = from_normal("h"),
        desc = "Window left (count; hands off at the edge)",
      },
      nav_down = {
        default = DEFAULTS.nav_down or nil,
        mode = "n",
        rhs = from_normal("j"),
        desc = "Window down (count; hands off at the edge)",
      },
      nav_up = {
        default = DEFAULTS.nav_up or nil,
        mode = "n",
        rhs = from_normal("k"),
        desc = "Window up (count; hands off at the edge)",
      },
      nav_right = {
        default = DEFAULTS.nav_right or nil,
        mode = "n",
        rhs = from_normal("l"),
        desc = "Window right (count; hands off at the edge)",
      },
      cheatsheet = {
        default = DEFAULTS.cheatsheet or nil,
        mode = { "n", "t" },
        rhs = function()
          terminal.cheatsheet()
        end,
        desc = "Cheatsheet of the shell this terminal runs",
      },
    },
  }, user)
end

return M
