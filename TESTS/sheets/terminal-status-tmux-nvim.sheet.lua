-- The status export with `$NVIM` set, everything real: private tmux servers (TESTS/sheets/_tmux.lua, never the
-- user's), Neovims with their own UI in the panes, and the status line read off an attached tmux client.
--   a) Neovim runs in a pane, a second one in its `:terminal`: the line keeps the mode of the OUTER one, which owns
--      the pane, while the inner one changes its mode.
--   b) tmux itself was started from a Neovim terminal, so every pane inherits that `$NVIM`: a Neovim in a pane is
--      nested in nothing and its status comes at once (the time is measured).
-- `terminal.status-tmux-nested` checks the calls against a recording stand-in, on Windows too (that one is the
-- feature sheet: without tmux this one is a skip, which CI does not accept from a feature sheet).
return {
  id = "terminal.status-tmux-nvim",
  title = "terminal.nvim: with $NVIM set, in real tmux: the outer Neovim keeps the status line, an inherited $NVIM does not hold it back",
  task = "terminal.nvim/handlauf-status-export-mit-nvim-in-echtem-tmux",
  sizes = { { rows = 50, cols = 100 } },
  limits = { wait = 30000, lua = 60000, expect = 30000 },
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
      dofile(_G.ROOT .. "/TESTS/sheets/_tmux.lua")
      _G.tmux_start("a", { from_terminal = false })
      _G.tmux_attach("a")]],
      note = "a private tmux server without $NVIM, a client is attached",
    },
    { wait = [[_G.line_mode("a") == ""]], note = "a) the status line is drawn, no mode in it yet" },
    {
      lua = [[_G.pane_script("inner")
      _G.tmux_nvim("a", "outer")]],
      note = "the outer Neovim starts in a pane",
    },
    { wait = [[_G.line_mode("a") == "n"]], note = "the line shows its normal mode" },
    {
      expect = [[_G.remote("outer", "vim.env.NVIM == nil and vim.env.TMUX_PANE ~= nil")]],
      note = "it runs in the pane and is nested in nothing",
    },
    { lua = [[_G.tmux("a", "send-keys", "i")]] },
    { wait = [[_G.line_mode("a") == "i"]], note = "the line follows it into insert mode" },
    { lua = [[_G.tmux("a", "send-keys", "Escape")]] },
    { wait = [[_G.line_mode("a") == "n"]], note = "and back" },
    {
      lua = [[_G.tmux("a", "send-keys", "-l", ":terminal sh")
      _G.tmux("a", "send-keys", "Enter")]],
    },
    { wait = [[_G.remote("outer", "vim.bo.buftype == 'terminal'")]], note = ":terminal is open" },
    { lua = [[_G.tmux("a", "send-keys", "i")]] },
    { wait = [[_G.line_mode("a") == "t"]], note = "the line shows terminal mode" },
    {
      lua = [[_G.tmux("a", "send-keys", "-l", "./inner")
      _G.tmux("a", "send-keys", "Enter")]],
      note = "a second Neovim starts inside that terminal",
    },
    {
      wait = [[_G.remote("inner", "#vim.api.nvim_list_uis() == 1 and vim.v.vim_did_enter == 1")]],
      note = "it is up",
    },
    {
      expect = [[_G.remote("inner", "vim.env.NVIM") == _G.remote("outer", "vim.v.servername")
        and _G.remote("inner", "vim.env.TMUX_PANE") == _G.remote("outer", "vim.env.TMUX_PANE")]],
      note = "its $NVIM is the outer one, its $TMUX_PANE the outer one's pane",
    },
    { lua = [[_G.tmux("a", "send-keys", "i")]] },
    {
      wait = [[_G.remote("inner", "vim.api.nvim_get_mode().mode") == "i"]],
      note = "the INNER one is in insert mode",
    },
    {
      lua = [[_G.line_stays("a", "t", 3000)]],
      note = "a) the line keeps the mode of the outer one (3 s)",
    },
    {
      wait = [[_G.remote("inner", "#require('terminal.status').active() == 0")]],
      note = "the inner one has found out that the pane is not its own (not merely still asking)",
    },
    -- not <Esc>: in a terminal of the plugin that key is the outer one's (it leaves terminal mode)
    { lua = [[_G.tmux("a", "send-keys", "C-c")]] },
    {
      wait = [[_G.remote("inner", "vim.api.nvim_get_mode().mode") == "n"]],
      note = "the inner one is back in normal mode",
    },
    {
      lua = [[_G.line_stays("a", "t", 1000)]],
      note = "a) the line still shows the outer one's mode",
    },
    { lua = [[_G.tmux("a", "send-keys", "C-\\", "C-n")]] },
    {
      wait = [[_G.line_mode("a") == "nt"]],
      note = "the outer one leaves terminal mode: the line follows it, it was not stuck",
    },
    {
      lua = [[_G.tmux_start("b", { from_terminal = true })
      _G.tmux_attach("b")]],
      note = "b) a second private server, started from a :terminal of this editor",
    },
    { wait = [[_G.line_mode("b") == ""]], note = "its status line is drawn, no mode in it yet" },
    {
      lua = [[local t0 = vim.uv.hrtime()
      _G.tmux_nvim("b", "pane")
      vim.wait(30000, function() return _G.line_mode("b") == "n" end, 5)
      _G.first_ms = _G.line_mode("b") == "n" and (vim.uv.hrtime() - t0) / 1e6 or nil]],
      note = "a Neovim starts in a pane of it",
    },
    {
      expect = [[_G.first_ms ~= nil]],
      note = "b) the status line shows its mode",
    },
    {
      expect = [[_G.remote("pane", "vim.env.NVIM") == vim.v.servername]],
      note = "though its $NVIM names this editor, which is running",
    },
    {
      measure = [[_G.first_ms]],
      name = "from the start of Neovim to its mode in the status line",
      unit = "ms",
      max = 5000,
      note = "b) without a noticeable delay (about 0.25 s, 0.5 s is the aim; the limit is for a loaded machine)",
    },
    { lua = [[_G.tmux("b", "send-keys", "i")]] },
    { wait = [[_G.line_mode("b") == "i"]], note = "and it follows the mode" },
    { lua = [[_G.tmux_end()]], note = "both servers end" },
    { expect = [[_G.tmux_gone()]] },
  },
}
