---@module 'terminal.bindings.keymaps'
--- Keymaps as named, overridable actions (`lib.nvim.bindings.keymap.register`).
---
--- Every action's default comes from `terminal.config.DEFAULTS.keymaps`; a user moves one with
--- `keymaps = { toggle = "<A-x>" }`, drops one with `toggle = false`, or binds nothing at all
--- with `preset = false`. An action whose default is `false` exists but is unbound until the user
--- gives it a key.
---
--- Two sets: the keys that work everywhere, and the ones between the terminals of a project (`new`,
--- `next`, `prev`, `goto`), which `attach` sets in each terminal of the native backend only.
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
  local job = vim.b.terminal_job_id
  if not job then
    return
  end
  local kind =
    require("lib.nvim.cross.shell_quote").shell_kind(require("terminal.config").shell_executable())
  vim.fn.chansend(job, { (kind == "cmd" or kind == "powershell") and "cls" or "clear", "" })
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
--- The actions between terminals: in the buffers of this plugin's terminals, nowhere else.
---@type table<string, true>
local IN_TERMINALS = { new = true, next = true, prev = true, ["goto"] = true }

---@internal
--- The name these are registered under beside the global ones.
local SURFACE = "terminals"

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
---@return table|false
local function part_of(user, in_terminals)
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
    local pattern = out["goto"]
    out["goto"] = nil
    for n = 1, 9 do
      out["goto_" .. n] = digit_keys(pattern, n)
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
      if type(map.desc) == "string" and vim.startswith(map.desc, "terminal: ") then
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
  local order = { "new", "next", "prev" }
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
    part_of(cfg_keymaps, true),
    { surface = SURFACE, buffer = bufnr, bind = bufnr ~= nil }
  )
end

--- The key an action has now, the first when it has several: for the texts that name it. nil when it is
--- switched off. For `goto` it is the pattern.
---@param action string
---@return string|nil
function M.key_of(action)
  local keymaps = require("terminal.config").get("keymaps")
  if type(keymaps) ~= "table" or keymaps.preset == false then
    return nil
  end
  local key = keymaps[action]
  if type(key) == "table" then
    key = key[1]
  end
  return type(key) == "string" and key ~= "" and key or nil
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
        local current = vim.fn.maparg(entry.lhs, mode, false, true)
        if
          type(current) == "table"
          and type(current.desc) == "string"
          and vim.startswith(current.desc, "terminal: ")
        then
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
  -- The terminals that are open already: what an earlier `setup()` set goes, the new keys come.
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.b[bufnr][require("terminal.core.context").BUFFER_VAR] then
      detach(bufnr)
      M.attach(bufnr)
    end
  end

  keymap.register("terminal", {
    order = {
      "toggle",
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
  }, part_of(cfg.keymaps, false))
end

return M
