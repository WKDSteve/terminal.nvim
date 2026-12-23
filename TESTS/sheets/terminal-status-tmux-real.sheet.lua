-- Inside a REAL tmux server (a private one, on its own socket, never the user's): the status of this Neovim goes
-- into its pane and tmux's own status line shows it. `terminal.status-tmux` checks the calls against a recording
-- stand-in; this sheet lets real tmux answer: `#{@terminal_mode}` in `status-right` follows the mode, the first
-- status is there without a noticeable delay, and a mode change does not lag behind. tmux does not run on Windows:
-- there (and where tmux is missing) the sheet is a skip with its reason; the WSL and Linux runs check it.
return {
  id = "terminal.status-tmux-real",
  title = "terminal.nvim: in a real tmux server the status line shows the mode of Neovim, from the start on",
  task = "terminal.nvim/live-check",
  requires = {
    {
      lua = [[vim.fn.has("win32") == 0]],
      reason = "tmux does not run on Windows (the WSL and Linux runs check this)",
    },
    { lua = [[vim.fn.executable("tmux") == 1]], reason = "tmux is not installed" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      -- short on purpose: a unix socket path ends at ~104 bytes, and the temp dir of a CI snapshot is longer
      _G.sock = "/tmp/terminal-sheet-tmux-" .. vim.uv.os_getpid() .. ".sock"
      _G.tmux = function(...)
        local r = vim.system(vim.list_extend({ "tmux", "-S", _G.sock, "-f", "/dev/null" }, { ... }), { text = true, timeout = 5000 }):wait()
        return vim.trim(r.stdout or ""), r.code
      end
      local pane, code = _G.tmux("new-session", "-d", "-s", "sheet", "-x", "100", "-y", "24", "-P", "-F", "#{pane_id}", "sleep 600")
      assert(code == 0 and pane:find("^%%%d+$"), "no tmux server: " .. tostring(pane))
      _G.pane = pane
      _G.tmux("set-option", "-g", "status-right", "mode=#{@terminal_mode}")
      _G.shown = function()
        return (_G.tmux("display-message", "-p", "-t", _G.pane, "#{T:status-right}"))
      end
      local pid = _G.tmux("display-message", "-p", "#{pid}")
      vim.env.TMUX = _G.sock .. "," .. pid .. ",0"
      vim.env.TMUX_PANE = _G.pane
      vim.env.NVIM = nil
      _G.t0 = vim.uv.hrtime()
      _G.setup()]],
      note = "a private tmux server with a pane; this editor is set up as if it ran in that pane",
    },
    {
      wait = [[_G.shown() == "mode=n"]],
      timeout = 5000,
      note = "tmux's status line shows the normal mode",
    },
    {
      expect = [[(vim.uv.hrtime() - _G.t0) / 1e6 < 1500]],
      note = "from setup to the first status under 1.5 s (the hand check says 0.5 s; a loaded machine gets slack)",
    },
    { input = "i", note = "insert mode" },
    {
      wait = [[_G.shown() == "mode=i"]],
      timeout = 5000,
      note = "the status line follows into insert mode",
    },
    { input = "<Esc>" },
    { wait = [[_G.shown() == "mode=n"]], timeout = 5000, note = "and back" },
    { input = "v" },
    { wait = [[_G.shown() == "mode=v"]], timeout = 5000, note = "visual mode too" },
    { input = "<Esc>" },
    { wait = [[_G.shown() == "mode=n"]], timeout = 5000 },
    {
      lua = [[local _, code = _G.tmux("kill-server")
      vim.env.TMUX = nil
      vim.env.TMUX_PANE = nil]],
      note = "the private server ends",
    },
  },
  manual = {
    "In the own tmux with a status line that shows #{@terminal_mode}: the mode follows Neovim's and nothing stays behind after :qa",
  },
}
