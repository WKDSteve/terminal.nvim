-- <C-s> in `:Terminal list` on a real screen: a Neovim in a pane of a private tmux (TESTS/sheets/_tmux.lua) asks for a
-- line, and what is typed there runs in the terminal of that row. `terminal.list` answers the question from the sheet,
-- since input() does not wait in its child; a pty sheet has no way to let it wait either.
return {
  id = "terminal.list-tmux-real",
  title = "terminal.nvim: <C-s> in :Terminal list asks on the screen, and the typed line runs in that terminal",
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
      _G.press = function(...) _G.tmux("a", "send-keys", "-t", _G.E, ...) end
      _G.screen = function(text)
        return _G.tmux("a", "capture-pane", "-p", "-t", _G.E):find(text, 1, true) ~= nil
      end]],
      note = "a private tmux server with Neovim in a pane",
    },
    { wait = [[_G.tmux_of("a", _G.E, "#{@terminal_mode}") == "n"]] },
    { lua = [[_G.press(":Terminal open alpha --layout=split", "Enter")]] },
    { wait = [[_G.tmux_of("a", _G.E, "#{@terminal_mode}") == "t"]] },
    { lua = [[_G.press("C-\\", "C-n", ":Terminal hide alpha", "Enter", ":Terminal open beta --layout=split", "Enter")]] },
    {
      wait = [[_G.remote("editor", "#require('terminal').names() == 2 and vim.api.nvim_get_mode().mode == 't'")]],
      note = "two terminals, beta on the screen",
    },
    { lua = [[_G.press("C-\\", "C-n", ":Terminal list", "Enter")]] },
    { wait = [[_G.remote("editor", "vim.bo.filetype == 'lib-kit-picker-prompt'")]], note = "the picker" },
    { lua = [[_G.press("-l", "beta")]] },
    { wait = [[_G.remote("editor", "vim.api.nvim_get_current_line():find('beta', 1, true) ~= nil")]] },
    { lua = [[vim.wait(300) _G.press("C-s")]], note = "the prompt debounces its filter; then <C-s>" },
    { wait = [[_G.screen("Send to beta (Enter runs it):")]], note = "the question is on the screen" },
    { lua = [[_G.press("-l", "echo picked$((40+2))")]] },
    { wait = [[_G.screen("(Enter runs it): echo picked$((40+2))")]], note = "and so is what is typed" },
    { lua = [[_G.press("Enter")]] },
    { wait = [[_G.screen("picked42")]], note = "it ran in beta, the terminal on the screen" },
    { lua = [[_G.tmux_end()]], note = "the private server ends" },
    { expect = [[_G.tmux_gone()]] },
  },
}
