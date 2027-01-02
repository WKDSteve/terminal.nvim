-- Two Neovims side by side in a REAL tmux (a private server of TESTS/sheets/_tmux.lua, never the user's): <C-l> at the
-- right edge of the left one gives the focus to the pane on the right, <C-h> brings it back, from a `:terminal` too;
-- each pane has the status of its own Neovim, and `:qa` takes it away. `terminal.navigate-handoff` and
-- `terminal.status-tmux` check the calls against a recording stand-in, on Windows too.
return {
  id = "terminal.navigate-tmux-real",
  title = "terminal.nvim: two Neovims in two tmux panes: the edge keys move the focus, each pane keeps its own status",
  task = "terminal.nvim/live-check",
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
      _G.pane_script("right")
      _G.tmux_start("a", { from_terminal = false })
      _G.tmux_attach("a")
      _G.tmux_nvim("a", "left")
      _G.L = _G.tmux_focus("a")
      _G.tmux("a", "split-window", "-h", "-c", "#{pane_current_path}")
      _G.R = _G.tmux_focus("a")
      assert(_G.L ~= _G.R)
      _G.press = function(pane, ...) _G.tmux("a", "send-keys", "-t", pane, ...) end
      _G.mode = function(pane) return _G.tmux_of("a", pane, "#{@terminal_mode}") end]],
      note = "a private tmux server: Neovim in the left pane, a shell in the right one",
    },
    { wait = [[_G.mode(_G.L) == "n"]], note = "the left Neovim is up" },
    { lua = [[_G.press(_G.R, "./right", "Enter")]], note = "a second one, out of the shell on the right" },
    { wait = [[_G.mode(_G.R) == "n"]], note = "it is up too" },

    { lua = [[_G.press(_G.R, "i")]] },
    { wait = [[_G.mode(_G.R) == "i"]] },
    { expect = [[_G.mode(_G.L) == "n"]], note = "insert mode on the right is no matter of the left pane" },
    { lua = [[_G.press(_G.R, "Escape")]] },
    { wait = [[_G.mode(_G.R) == "n"]] },

    { lua = [[_G.press(_G.R, "C-h")]], note = "<C-h> at the left edge of the right Neovim" },
    { wait = [[_G.tmux_focus("a") == _G.L]], note = "the left pane has the focus" },
    { lua = [[_G.press(_G.L, "C-l")]], note = "<C-l> at the right edge of the left one" },
    { wait = [[_G.tmux_focus("a") == _G.R]], note = "and the right pane has it again" },
    { lua = [[_G.press(_G.R, "C-l") vim.wait(500)]], note = "nothing is right of that one" },
    { expect = [[_G.tmux_focus("a") == _G.R]], note = "tmux does not go round to the other side" },

    { lua = [[_G.press(_G.R, "C-h")]] },
    { wait = [[_G.tmux_focus("a") == _G.L]] },
    { lua = [[_G.press(_G.L, ":vsplit", "Enter") _G.press(_G.L, "C-w", "h")]], note = "two windows in the left Neovim" },
    { wait = [[_G.remote("left", "vim.fn.winnr() == 1 and vim.fn.winnr('$') == 2")]] },
    { lua = [[_G.press(_G.L, "C-l")]] },
    { wait = [[_G.remote("left", "vim.fn.winnr() == 2")]], note = "<C-l> goes to the next window first" },
    { expect = [[_G.tmux_focus("a") == _G.L]], note = "and stays in the pane" },
    { lua = [[_G.press(_G.L, ":only", "Enter") _G.press(_G.L, ":Terminal open work --layout=split", "Enter")]] },
    { wait = [[_G.mode(_G.L) == "t"]], note = "a terminal of the plugin, in terminal mode" },
    { lua = [[_G.press(_G.L, "C-l")]] },
    { wait = [[_G.tmux_focus("a") == _G.R]], note = "<C-l> gives the focus away from there too" },

    { lua = [[_G.press(_G.R, ":qa", "Enter")]], note = "the right Neovim quits, its shell stays" },
    {
      wait = [[_G.tmux_of("a", _G.R, "#{pane_current_command}") ~= "nvim" and _G.mode(_G.R) == ""]],
      note = "nothing of its status stays behind",
    },
    { expect = [[_G.tmux_of("a", _G.R, "#{@terminal_file}#{@terminal_branch}#{@terminal_mod}") == ""]] },
    { expect = [[_G.mode(_G.L) ~= ""]], note = "the left pane keeps its own" },

    { lua = [[_G.tmux_end()]], note = "the private server ends" },
    { expect = [[_G.tmux_gone()]] },
  },
}
