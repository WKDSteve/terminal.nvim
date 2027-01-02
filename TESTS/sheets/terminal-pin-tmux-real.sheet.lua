-- `:Terminal pin` and `:Terminal adopt` in a REAL tmux (a private server of TESTS/sheets/_tmux.lua, never the user's):
-- the terminal becomes a pane on the right, adopt shows that pane's screen in a buffer and follows it, a line sent
-- goes there, and the pane with its shell outlives Neovim. `terminal.pin-adopt` has the refusals and a fake
-- multiplexer, on Windows too. A Neovim started afterwards does not know the pane (docs/commands.md, Pin and adopt).
return {
  id = "terminal.pin-tmux-real",
  title = "terminal.nvim: :Terminal pin makes a real tmux pane that outlives Neovim, adopt follows its screen",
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
      _G.tmux_start("a", { from_terminal = false })
      _G.tmux_attach("a")
      _G.tmux_nvim("a", "editor")
      _G.E = _G.tmux_focus("a")
      _G.ex = function(line) _G.tmux("a", "send-keys", "-t", _G.E, ":" .. line, "Enter") end
      _G.panes = function() return vim.split((_G.tmux("a", "list-panes", "-t", _G.E, "-F", "#{pane_id}")), "\n") end]],
      note = "a private tmux server with Neovim in a pane",
    },
    { wait = [[_G.tmux_of("a", _G.E, "#{@terminal_mode}") == "n"]] },
    { lua = [[_G.ex("Terminal open work --layout=split")]] },
    { wait = [[_G.tmux_of("a", _G.E, "#{@terminal_mode}") == "t"]], note = "a native terminal" },
    { lua = [[_G.tmux("a", "send-keys", "-t", _G.E, "C-\\", "C-n")]] },
    { wait = [[_G.tmux_of("a", _G.E, "#{@terminal_mode}") == "nt"]] },
    { lua = [[_G.ex("Terminal pin work")]] },
    { wait = [[#_G.panes() == 2]], note = "pinned: a second pane" },
    {
      lua = [[for _, p in ipairs(_G.panes()) do if p ~= _G.E then _G.P = p end end]],
    },
    {
      expect = [[_G.tmux_of("a", _G.P, "#{pane_at_right}#{pane_at_left}") == "10"]],
      note = "on the right of Neovim",
    },
    { expect = [[_G.remote("editor", "#require('terminal').list()") == 1]], note = "one terminal, under its name" },

    { lua = [[_G.ex("Terminal adopt work")]] },
    { wait = [[_G.remote("editor", "vim.api.nvim_buf_get_name(0):find('terminal://tmux/', 1, true) ~= nil")]], note = "its screen in a buffer" },
    { expect = [[_G.remote("editor", "vim.bo.modifiable") == false]] },
    {
      lua = [[_G.remote("editor", "(function() _G.view = vim.api.nvim_get_current_buf() return 1 end)()")
      _G.ex("new")
      _G.tmux("a", "send-keys", "-t", _G.E, "-l", "iecho pin$((40+2))")
      _G.tmux("a", "send-keys", "-t", _G.E, "Escape")
      _G.ex("Terminal send line work --exec")]],
      note = "a line of another buffer, sent to the terminal",
    },
    {
      wait = [[_G.tmux("a", "capture-pane", "-p", "-t", _G.P):find("pin42", 1, true) ~= nil]],
      note = "its shell ran it",
    },
    {
      wait = [[_G.remote("editor", "table.concat(vim.api.nvim_buf_get_lines(_G.view, 0, -1, false), '|'):find('pin42', 1, true) ~= nil")]],
      note = "and the buffer follows the screen",
    },

    { lua = [[_G.shell_pid = _G.tmux_of("a", _G.P, "#{pane_pid}") _G.ex("qa!")]], note = "Neovim quits" },
    { wait = [[not vim.tbl_contains(vim.split((_G.tmux("a", "list-panes", "-a", "-F", "#{pane_id}")), "\n"), _G.E)]] },
    { expect = [[_G.tmux_of("a", _G.P, "#{pane_pid}") == _G.shell_pid]], note = "the pane lives on, with the same shell" },
    { lua = [[_G.tmux("a", "send-keys", "-t", _G.P, "echo alive$((1+1))", "Enter")]] },
    { wait = [[_G.tmux("a", "capture-pane", "-p", "-t", _G.P):find("alive2", 1, true) ~= nil]], note = "which still answers" },

    { lua = [[_G.tmux_end()]], note = "the private server ends" },
    { expect = [[_G.tmux_gone()]] },
  },
}
