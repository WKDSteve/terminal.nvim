-- Bindings checklist: several terminals in one window: <A-+>, <A-n>, <A-p>, <A-1>..<A-9>, <A-?>, N<A-h>, the bar in
-- the frame and in the winbar, and what appears when the terminal on the screen ends.
return {
  id = "terminal.tabs",
  feature = "terminal.tabs",
  title = "terminal.nvim: several terminals in one window, the bar and the overview",
  task = "terminal.nvim/live-check",
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.setup()
      _G.home = vim.api.nvim_get_current_win()
      -- the bar without its strokes, one blank between the words
      _G.bar = function(win)
        win = win or _G.float
        local text = ""
        if vim.api.nvim_win_get_config(win).relative ~= "" then
          for _, chunk in ipairs(vim.api.nvim_win_get_config(win).title or {}) do
            text = text .. chunk[1]
          end
        else
          local winbar = vim.api.nvim_get_option_value("winbar", { win = win, scope = "local" })
          text = vim.api.nvim_eval_statusline(winbar, { winid = win, use_winbar = true }).str
        end
        return vim.trim((text:gsub("─", " "):gsub("%s+", " ")))
      end
      _G.mode = function()
        return vim.api.nvim_get_mode().mode
      end
      _G.on = function(name)
        return vim.api.nvim_get_current_win() == _G.win_of(name)
      end]],
    },

    { keys = "<A-h>", note = "the first terminal" },
    { wait = [[_G.ready("main")]], timeout = 8000 },
    { lua = [[_G.float = vim.api.nvim_get_current_win()]] },
    {
      expect = [[_G.bar() == "main 1 + ?"]],
      note = "one terminal already shows what else there is",
    },
    {
      expect = [[vim.fn.strdisplaywidth(table.concat(vim.tbl_map(function(c) return c[1] end, vim.api.nvim_win_get_config(_G.float).title))) == vim.api.nvim_win_get_width(_G.float)]],
      note = "the bar is as wide as the frame",
    },

    { input = "<A-+>", note = "a new one, typed in terminal mode" },
    { wait = [[_G.names() == "2,main" and _G.ready("2")]], timeout = 8000 },
    { expect = [[_G.win_of("2") == _G.float]], note = "in the same window" },
    { expect = [[_G.win_of("main") == nil and _G.term("main") ~= nil]] },
    { wait = [[_G.bar() == "2 1 [2] + ?"]] },
    { wait = [[_G.mode() == "t"]], note = "still in terminal mode" },
    { input = "echo two>two.txt<CR>", note = "what is typed goes into the new one" },
    { wait = [[_G.wrote("two.txt", "two") and _G.ready("2")]], timeout = 8000 },

    { input = "<A-+>", note = "a third one" },
    { wait = [[_G.names() == "2,3,main" and _G.ready("3")]], timeout = 8000 },
    { input = "<A-n>", note = "next: after the last one comes the first" },
    { wait = [[_G.win_of("main") == _G.float and _G.bar() == "main [1] 2 3 + ?"]] },
    { input = "<A-p>", note = "previous: back to the last one" },
    { wait = [[_G.win_of("3") == _G.float]] },
    { input = "<A-2>", note = "a digit goes there" },
    { wait = [[_G.win_of("2") == _G.float and _G.mode() == "t"]] },
    { input = "<Esc>", note = "the keys work in normal mode as well" },
    { wait = [[_G.mode() == "nt"]] },
    { input = "<A-1>" },
    { wait = [[_G.win_of("main") == _G.float]] },
    { wait = [[_G.mode() == "t"]], note = "and end in terminal mode" },
    { input = "<A-7>", note = "a number nobody has is said, nothing is started" },
    { wait = [[_G.noted("no terminal 7 in this project")]] },
    { expect = [[_G.names() == "2,3,main" and _G.win_of("main") == _G.float]] },

    { input = "<A-2>", note = "leave it" },
    { wait = [[_G.win_of("2") == _G.float and _G.bar() == "2 1 [2] 3 + ?"]] },
    {
      lua = [[vim.wait(300) vim.api.nvim_chan_send(_G.term("main").job, "echo later\r")]],
      note = "a line runs in the hidden one (`send` would show it)",
    },
    { wait = [[_G.bar() == "2 1* [2] 3 + ?"]], timeout = 8000, note = "new output has its sign" },
    { input = "<A-1>" },
    { wait = [[_G.bar() == "main [1] 2 3 + ?"]], note = "seen: the sign is gone" },

    { input = "<A-?>", note = "the overview" },
    { wait = [[vim.bo.filetype == "terminal-overview"]] },
    { wait = [[_G.mode() == "n"]] },
    {
      expect = [[vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:find("[1] main   running", 1, true) ~= nil]],
    },
    { expect = [[vim.fn.search("Alt-h  hide this one", "nw") > 0]] },
    { input = "3", note = "a digit goes there" },
    { wait = [[_G.win_of("3") == _G.float and _G.on("3") and _G.mode() == "t"]] },
    { input = "<A-?>" },
    { wait = [[vim.bo.filetype == "terminal-overview"]] },
    { input = "q", note = "q goes back, into terminal mode" },
    { wait = [[_G.on("3") and _G.mode() == "t"]] },

    {
      lua = [[vim.wait(500)]],
      note = "a pty closed right after a resize can take Neovim down on Windows (TESTS/support/jobs.lua)",
    },
    { input = "exit<CR>", note = "the shell on the screen ends: the one used before it appears" },
    { wait = [[_G.names() == "2,main" and _G.win_of("main") == _G.float]], timeout = 8000 },
    { wait = [[_G.on("main") and _G.mode() == "t"]] },
    { input = "echo main>main.txt<CR>", note = "and takes what is typed" },
    { wait = [[_G.wrote("main.txt", "main")]], timeout = 8000 },
    { input = "<A-?>" },
    { wait = [[vim.bo.filetype == "terminal-overview"]] },
    { lua = [[vim.wait(500)]] },
    { input = "x", note = "x closes the one on the line" },
    { wait = [[_G.names() == "2" and _G.win_of("2") == _G.float]], timeout = 8000 },
    { expect = [[vim.bo.filetype == "terminal-overview"]], note = "the overview stays" },
    { input = "+", note = "plus starts one; 1 is main's alone, so it is 3" },
    { wait = [[_G.names() == "2,3" and _G.on("3")]], timeout = 8000 },
    { wait = [[_G.ready("3")]], timeout = 8000 },
    { input = "<A-h>", note = "hides the one the cursor is in" },
    { wait = [[_G.win_of("3") == nil and vim.api.nvim_get_current_win() == _G.home]] },
    { input = "<A-h>", note = "and brings that one back" },
    { wait = [[_G.on("3")]] },
    { input = "<Esc>" },
    { wait = [[_G.mode() == "nt"]] },
    { input = "1<A-h>", note = "1 is main, started again in this window" },
    { wait = [[_G.names() == "2,3,main" and _G.on("main")]], timeout = 8000 },
    { wait = [[_G.ready("main") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<A-h>" },
    { wait = [[vim.api.nvim_get_current_win() == _G.home]] },

    { keys = ":Terminal open 2 --layout=split<CR>", note = "a split has the bar in its winbar" },
    { wait = [[_G.on("2")]] },
    { wait = [[_G.bar(_G.win_of("2")) == "2 1 [2] 3 + ?"]] },
    { input = "<C-\\><C-n>:Terminal next<CR>", note = "the command does what the key does" },
    { wait = [[_G.on("3")]] },
    { input = "<C-\\><C-n>:Terminal new<CR>", note = "and so does this one" },
    { wait = [[_G.names() == "2,3,4,main" and _G.on("4")]], timeout = 8000 },
    { wait = [[_G.bar(_G.win_of("4")) == "4 1 2 3 [4] + ?"]] },
    { expect = [[#vim.api.nvim_list_wins() == 2]], note = "one window for all of them" },
  },
  manual = {
    "In a real session: a click on a number, on + and on ? in the winbar of a split does what the key does",
    "In your terminal program: Alt with a digit, + and ? reach Neovim (some use them for their own tabs)",
  },
}
