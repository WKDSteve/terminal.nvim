-- Bindings checklist: `shell` is a list and names the program of the 'shell' option. Neovim deletes the buffer of such a terminal
-- itself after a clean exit; the terminals of the plugin are left alone, a `:terminal` of the user is not.
return {
  id = "terminal.shell-list",
  feature = "terminal.tabs",
  title = "terminal.nvim: a terminal whose shell is the 'shell' option ends like any other",
  task = "terminal.nvim/live-check",
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.setup()
      local shell = require("terminal.config").get("shell")
      assert(type(shell) == "table", "the shell of the sheets is a list")
      -- (what Neovim compares the option with is the argv of the job, the program with its whole path)
      vim.o.shell = vim.fn.exepath(shell[1])
      _G.home = vim.api.nvim_get_current_win()
      _G.mode = function()
        return vim.api.nvim_get_mode().mode
      end
      _G.on = function(name)
        return vim.api.nvim_get_current_win() == _G.win_of(name)
      end
      _G.handlers = function()
        return #vim.api.nvim_get_autocmds({ group = "nvim.terminal", event = "TermClose" })
      end
      _G.before = _G.handlers()
      _G.wiped = {}
      vim.api.nvim_create_autocmd("BufWipeout", {
        callback = function(ev)
          _G.wiped[ev.buf] = true
        end,
      })]],
    },
    { keys = "<A-h>", note = "the first terminal" },
    { wait = [[_G.ready("main")]], timeout = 8000 },
    { lua = [[_G.float = vim.api.nvim_get_current_win()]] },
    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[vim.wait(500)]],
      note = "a pty closed right after a resize (TESTS/support/jobs.lua)",
    },
    { input = "exit<CR>", note = "a clean exit" },
    { wait = [[_G.names() == "main"]], timeout = 8000 },
    {
      wait = [[_G.win_of("main") == _G.float and _G.on("main")]],
      note = "the one before it, same window",
    },
    { wait = [[_G.mode() == "t"]] },

    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.wait(500)]] },
    { input = "exit 3<CR>", note = "an exit with an error" },
    {
      wait = [[_G.names() == "main" and _G.win_of("main") == _G.float and _G.on("main")]],
      timeout = 8000,
    },

    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<A-p>", note = "2 is hidden when it ends" },
    { wait = [[_G.on("main") and _G.win_of("2") == nil]] },
    { lua = [[vim.wait(500) vim.api.nvim_chan_send(_G.term("2").job, "exit\r")]] },
    { wait = [[_G.names() == "main"]], timeout = 8000 },
    { expect = [[_G.win_of("main") == _G.float and _G.on("main")]], note = "nothing moves" },

    { lua = [[vim.wait(500)]] },
    { input = "exit<CR>", note = "the last one" },
    { wait = [[_G.names() == "" and not vim.api.nvim_win_is_valid(_G.float)]], timeout = 8000 },
    {
      wait = [[vim.api.nvim_get_current_win() == _G.home and _G.mode() == "n"]],
      note = "closes the window",
    },

    { keys = "<A-h>", note = "the same command as the job of a run" },
    { wait = [[_G.ready("main")]], timeout = 8000 },
    {
      lua = [[require("terminal").run(require("terminal.config").get("shell"),
        { direct = true, name = "job", close = "never", layout = "split" })]],
    },
    { wait = [[_G.on("job") and _G.ready("job") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.wait(500)]] },
    { input = "exit<CR>" },
    { wait = [[(_G.term_any("job") or {}).exited == true]], timeout = 8000 },
    {
      expect = [[vim.api.nvim_get_current_buf() == _G.term_any("job").bufnr]],
      note = "`close = never` keeps its output on the screen",
    },
    {
      lua = [[vim.cmd("stopinsert") require("terminal").close({ name = "job" }) vim.api.nvim_set_current_win(_G.home)]],
    },
    { wait = [[_G.mode() == "n" and vim.api.nvim_get_current_win() == _G.home]] },

    {
      lua = [[vim.cmd("split | terminal") _G.own = vim.api.nvim_get_current_buf()]],
      note = "a :terminal",
    },
    { input = "i" },
    {
      wait = [[_G.mode() == "t" and vim.trim(table.concat(vim.api.nvim_buf_get_lines(_G.own, 0, -1, false))) ~= ""]],
      timeout = 8000,
    },
    { lua = [[vim.wait(500)]] },
    { input = "exit<CR>" },
    {
      wait = [[not vim.api.nvim_buf_is_valid(_G.own)]],
      timeout = 8000,
      note = "Neovim closes it as ever",
    },
    { expect = [[_G.wiped[_G.own] == true]], note = "and says so to the autocommands of the user" },
    {
      lua = [[_G.ids = function()
        return vim.inspect(vim.tbl_map(function(a)
          return a.id
        end, vim.api.nvim_get_autocmds({ group = "nvim.terminal", event = "TermClose" })))
      end
      _G.first = _G.ids()
      _G.setup()
      require("terminal").open()
      require("terminal").new()]],
      note = "a second setup and more terminals",
    },
    {
      expect = [[_G.handlers() == _G.before and _G.ids() == _G.first]],
      note = "change its handlers once only",
    },

    { wait = [[_G.on("2") and _G.ready("2")]], timeout = 8000 },
    {
      lua = [[_G.fake_multiplexer("hello from the pane\n")
      _G.setup()
      vim.wait(500)
      require("terminal").pin({ name = "2", backend = "wezterm", layout = "split" })]],
      note = "2 is pinned: a pane has no place in the window",
    },
    { wait = [[_G.term("2") ~= nil and _G.term("2").backend == "wezterm"]], timeout = 5000 },
    { lua = [[require("terminal").open()]] },
    { wait = [[_G.on("main") and _G.ready("main") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[_G.float = vim.api.nvim_get_current_win() vim.wait(500)]] },
    { input = "exit<CR>" },
    { wait = [[_G.names() == "2" and not vim.api.nvim_win_is_valid(_G.float)]], timeout = 8000 },

    {
      lua = [[vim.api.nvim_del_augroup_by_name("nvim.terminal") require("terminal").open()]],
      note = "a user who removed Neovim's handlers",
    },
    { wait = [[_G.on("main") and _G.ready("main")]], timeout = 8000 },
  },
}
