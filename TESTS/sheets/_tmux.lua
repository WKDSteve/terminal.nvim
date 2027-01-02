-- TESTS/sheets/_tmux.lua -- real tmux servers for the sheets that need one. Not a sheet; loaded with `dofile` after
-- _helpers.lua (it uses ROOT and DIR).
--
-- Every server is private: its own socket in a temp folder, its own configuration (`-f`, never ~/.tmux.conf), HOME
-- and XDG_* in that folder, TMUX and TMUX_PANE taken out of the environment, no display and no clipboard. It cannot
-- outlive the sheet: `_G.tmux_end()` ends it, so does the exit of this editor, and when this editor is killed the
-- first window of the server notices and ends it.

-- short on purpose: a unix socket path ends at ~104 bytes, and the temp dir of a CI snapshot is longer
local BASE = ("/tmp/terminal-sheet-%d"):format(vim.uv.os_getpid())
local NVIM = vim.v.progpath

vim.fn.mkdir(BASE, "p", tonumber("700", 8) --[[@as any]])
for _, dir in ipairs({ "home", "config", "data", "state", "cache", "run" }) do
  vim.fn.mkdir(BASE .. "/" .. dir, "p", tonumber("700", 8) --[[@as any]])
end

---@param name string
---@param lines string[]
---@return string path
local function write(name, lines)
  local path = BASE .. "/" .. name
  vim.fn.writefile(lines, path)
  return path
end

local sockets = {} ---@type table<string, string> name -> socket, of the servers that were started
local pids = {} ---@type table<string, integer> name -> pid of that server
local shown = {} ---@type table<string, integer> name -> buffer of the attached client
local channels = {} ---@type table<string, integer> name -> RPC channel to a Neovim in a pane

-- `env` in front of every tmux: the server hands its environment to each pane.
local CLEAN = {
  "env",
  "-u",
  "TMUX",
  "-u",
  "TMUX_PANE",
  "-u",
  "WEZTERM_PANE",
  "-u",
  "DISPLAY",
  "-u",
  "WAYLAND_DISPLAY",
  "HOME=" .. BASE .. "/home",
  "XDG_CONFIG_HOME=" .. BASE .. "/config",
  "XDG_DATA_HOME=" .. BASE .. "/data",
  "XDG_STATE_HOME=" .. BASE .. "/state",
  "XDG_CACHE_HOME=" .. BASE .. "/cache",
  "XDG_RUNTIME_DIR=" .. BASE .. "/run",
}

local CONF = write("tmux.conf", {
  "set -g default-shell /bin/sh",
  "set -g default-terminal tmux-256color",
  "set -g set-clipboard off",
  "set -s escape-time 0",
  "set -g status-left ''",
  "set -g window-status-format ''",
  "set -g window-status-current-format ''",
  "set -g status-right 'mode=[#{@terminal_mode}]'",
})

-- The configuration of every Neovim in a pane: this plugin and lib.nvim, nothing else.
local lib = vim.api.nvim_get_runtime_file("lua/lib/nvim", false)[1]
local INIT = write("init.lua", {
  ("vim.opt.rtp:prepend(%q)"):format(_G.ROOT),
  ("vim.opt.rtp:append(%q)"):format(vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(lib)))),
  "vim.o.swapfile = false",
  "vim.opt.shortmess:append('I')",
  "require('terminal').setup({ shell = { 'sh' }, keymaps = {"
    .. " nav_left = '<C-h>', nav_right = '<C-l>', window_right = '<C-l>' } })",
})

---The command line of a Neovim for a pane, reachable for `_G.remote(name, ...)`.
---@param name string
---@return string[]
function _G.pane_nvim(name)
  return { NVIM, "-u", INIT, "-i", "NONE", "--listen", ("%s/%s.sock"):format(BASE, name) }
end

---Writes that command line as the script `./<name>` of the folder the panes start in.
---@param name string
function _G.pane_script(name)
  local path = write(name, { "#!/bin/sh", "exec " .. table.concat(_G.pane_nvim(name), " ") })
  vim.fn.setfperm(path, "rwx------")
end

---@param name string the server
---@param ... string arguments of tmux
---@return string[]
local function argv(name, ...)
  local cmd = vim.list_extend({}, CLEAN)
  return vim.list_extend(cmd, { "tmux", "-S", sockets[name], "-f", CONF, ... })
end

---Runs a tmux command on the server `name`.
---@return string stdout
---@return integer code
function _G.tmux(name, ...)
  local r = vim.system(argv(name, ...), { text = true, timeout = 10000 }):wait()
  return vim.trim(r.stdout or ""), r.code
end

---Runs `cmd` in a :terminal of this editor, shown in a window of its own.
---@param cmd string[]
---@return integer buf
---@return integer job
local function in_terminal(cmd)
  vim.cmd("botright new")
  local job = vim.fn.jobstart(cmd, { term = true })
  assert(job > 0, "the terminal did not start")
  return vim.api.nvim_get_current_buf(), job
end

---Starts the private server `name`. `from_terminal`: out of a :terminal of this editor, so the server inherits that
---terminal's `$NVIM` and hands it to every pane; without it no pane has a `$NVIM`.
---@param name string
---@param opts { from_terminal: boolean }
function _G.tmux_start(name, opts)
  sockets[name] = ("%s/%s.tmux"):format(BASE, name)
  local watch = write(name .. ".watch", {
    ("while kill -0 %d 2>/dev/null; do sleep 1; done"):format(vim.uv.os_getpid()),
    "trap '' HUP", -- kill-server hangs up on this shell too, the folder is still to go
    -- all of them before the folder goes: without its socket a server could not be told to end
    ("for s in %s/*.tmux; do tmux -S $s kill-server; done"):format(BASE),
    "rm -rf " .. BASE,
  })
  local cmd = argv(name, "new-session", "-d", "-x", "80", "-y", "20", "-c", BASE, "sh " .. watch)
  if opts.from_terminal then
    if vim.v.servername == "" then
      vim.fn.serverstart(BASE .. "/sheet.sock")
    end
    local _, job = in_terminal(cmd)
    vim.fn.jobwait({ job }, 10000)
    vim.cmd("bwipeout!")
  else
    -- `vim.system` sets `$NVIM` as a :terminal does
    vim.system(vim.list_extend({ "env", "-u", "NVIM" }, cmd), { timeout = 10000 }):wait()
  end
  local pid = _G.tmux(name, "display-message", "-p", "#{pid}")
  pids[name] = assert(tonumber(pid), "no tmux server " .. name)
end

---Starts the Neovim `pane` in a new window of the server `name`, in the folder of the scripts.
---@param name string
---@param pane string
function _G.tmux_nvim(name, pane)
  _G.tmux(name, "new-window", "-c", BASE, unpack(_G.pane_nvim(pane)))
end

---The id of the pane that has the focus in the server `name`.
---@param name string
---@return string
function _G.tmux_focus(name)
  return (_G.tmux(name, "display-message", "-p", "#{pane_id}"))
end

---The value of `format` in the pane `pane` of the server `name`.
---@param name string
---@param pane string
---@param format string
---@return string
function _G.tmux_of(name, pane, format)
  return (_G.tmux(name, "display-message", "-p", "-t", pane, format))
end

---Attaches a client to the server `name`, in a terminal of this editor: what it draws is what a user sees.
---@param name string
function _G.tmux_attach(name)
  shown[name] = in_terminal(argv(name, "attach-session"))
end

---The mode in the status line the attached client of `name` draws (nil: no status line there).
---@param name string
---@return string|nil
function _G.line_mode(name)
  local lines = vim.api.nvim_buf_get_lines(shown[name], 0, -1, false)
  for i = #lines, 1, -1 do
    if vim.trim(lines[i]) ~= "" then
      return lines[i]:match("mode=%[(.-)%]")
    end
  end
  return nil
end

---Whether the status line of `name` shows `mode` all the time for `ms`; else an error that says what came.
---@param name string
---@param mode string
---@param ms integer
function _G.line_stays(name, mode, ms)
  local other
  vim.wait(ms, function()
    local now = _G.line_mode(name)
    other = now ~= mode and tostring(now) or nil
    return other ~= nil
  end, 10)
  assert(other == nil, ("the status line shows mode=[%s], not [%s]"):format(tostring(other), mode))
end

---Evaluates a Lua expression in the Neovim `name` of a pane; nil while it is not there yet.
---@param name string
---@param expr string
---@return any
function _G.remote(name, expr)
  if not channels[name] then
    local address = ("%s/%s.sock"):format(BASE, name)
    local ok, channel = pcall(vim.fn.sockconnect, "pipe", address, { rpc = true })
    if not ok or channel == 0 then
      return nil
    end
    channels[name] = channel
  end
  local ok, value = pcall(vim.rpcrequest, channels[name], "nvim_exec_lua", "return " .. expr, {})
  if not ok or value == vim.NIL then
    return nil
  end
  return value
end

---Whether a server still answers on the socket of `name`. Asked there and not by its pid: an ended process keeps its
---pid until it is collected, which the init of a container may never do.
---@param name string
---@return boolean
local function answers(name)
  local _, code = _G.tmux(name, "has-session")
  return code == 0
end

local ended = true

---Ends every server this file started (each by its own socket; by its pid when it goes on answering there) and removes
---the folder with the sockets.
function _G.tmux_end()
  for name in pairs(sockets) do
    _G.tmux(name, "kill-server")
    local gone = vim.wait(5000, function()
      return not answers(name)
    end, 20)
    if not gone and pids[name] then
      vim.uv.kill(pids[name], "sigkill")
    end
    ended = ended and gone
  end
  sockets, channels = {}, {}
  vim.fn.delete(BASE, "rf")
end

---Whether every server ended when it was told to, and the folder with the sockets is gone.
---@return boolean
function _G.tmux_gone()
  return ended and next(sockets) == nil and vim.uv.fs_stat(BASE) == nil
end

vim.api.nvim_create_autocmd("VimLeavePre", { callback = _G.tmux_end })
