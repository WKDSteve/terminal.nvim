-- Inside a REAL tmux server (a private one of TESTS/sheets/_tmux.lua, never the user's): the status of this Neovim goes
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
      dofile(_G.ROOT .. "/TESTS/sheets/_tmux.lua")
      _G.tmux_start("real", { from_terminal = false })
      _G.pane = _G.tmux("real", "display-message", "-p", "#{pane_id}")
      assert(_G.pane:find("^%%%d+$"), "no pane: " .. _G.pane)
      _G.shown = function()
        return (_G.tmux("real", "display-message", "-p", "-t", _G.pane, "#{T:status-right}"))
      end
      vim.env.TMUX = _G.tmux("real", "display-message", "-p", "#{socket_path},#{pid},0")
      vim.env.TMUX_PANE = _G.pane
      vim.env.NVIM = nil
      _G.t0 = vim.uv.hrtime()
      _G.setup()]],
      note = "a private tmux server with a pane; this editor is set up as if it ran in that pane",
    },
    {
      wait = [[_G.shown() == "mode=[n]"]],
      timeout = 5000,
      note = "tmux's status line shows the normal mode",
    },
    {
      expect = [[(vim.uv.hrtime() - _G.t0) / 1e6 < 1500]],
      note = "from setup to the first status under 1.5 s (the hand check says 0.5 s; a loaded machine gets slack)",
    },
    { input = "i", note = "insert mode" },
    {
      wait = [[_G.shown() == "mode=[i]"]],
      timeout = 5000,
      note = "the status line follows into insert mode",
    },
    { input = "<Esc>" },
    { wait = [[_G.shown() == "mode=[n]"]], timeout = 5000, note = "and back" },
    { input = "v" },
    { wait = [[_G.shown() == "mode=[v]"]], timeout = 5000, note = "visual mode too" },
    { input = "<Esc>" },
    { wait = [[_G.shown() == "mode=[n]"]], timeout = 5000 },
    {
      lua = [[_G.tmux_end()
      vim.env.TMUX = nil
      vim.env.TMUX_PANE = nil]],
      note = "the private server ends",
    },
    { expect = [[_G.tmux_gone()]], note = "and leaves no socket" },
  },
  manual = {
    "In the own tmux with a status line that shows #{@terminal_mode}: the mode follows Neovim's and nothing stays behind after :qa",
  },
}
