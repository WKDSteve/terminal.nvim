-- Bindings checklist: a key typed after the shell of a terminal has ended and before the plugin has cleaned up. Neovim
-- deletes the buffer of an ended terminal at the next key in terminal mode. The moment is under a millisecond, so the
-- sheet holds the `on_exit` of the jobs back for as long as it needs.
return {
  id = "terminal.key-after-exit",
  feature = "terminal.tabs",
  title = "terminal.nvim: what is typed right after a shell ended goes to the terminal that takes its window",
  task = "terminal.nvim/live-check",
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.setup()
      _G.home = vim.api.nvim_get_current_win()
      _G.mode = function()
        return vim.api.nvim_get_mode().mode
      end
      _G.on = function(name)
        return vim.api.nvim_get_current_win() == _G.win_of(name)
      end
      _G.ended, _G.held, _G.entered = 0, {}, {}
      vim.api.nvim_create_autocmd("BufEnter", {
        callback = function(ev)
          _G.entered[ev.buf] = (_G.entered[ev.buf] or 0) + 1
        end,
      })
      vim.api.nvim_create_autocmd("TermClose", {
        callback = function()
          _G.ended = _G.ended + 1
        end,
      })
      local start = vim.fn.jobstart
      vim.fn.jobstart = function(cmd, opts)
        local on_exit = opts.on_exit
        opts.on_exit = function(...)
          local args = { ... }
          if not _G.hold then
            return on_exit(...)
          end
          _G.held[#_G.held + 1] = function()
            on_exit(unpack(args))
          end
        end
        return start(cmd, opts)
      end
      -- the plugin hears of the exit at last
      _G.release = function()
        _G.hold = false
        for _, go_on in ipairs(_G.held) do
          go_on()
        end
        _G.held = {}
      end
      -- what a file of the shell's directory holds, line by line
      _G.lines = function(file)
        local path = _G.DIR .. "/" .. file
        return vim.uv.fs_stat(path) and table.concat(vim.tbl_map(vim.trim, vim.fn.readfile(path)), "|") or ""
      end]],
    },
    { keys = "<A-h>", note = "the first terminal" },
    { wait = [[_G.ready("main")]], timeout = 8000 },
    { lua = [[_G.float = vim.api.nvim_get_current_win()]] },
    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<A-+>" },
    { wait = [[_G.on("3") and _G.ready("3") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<A-1>", note = "main is the one used before 3" },
    { wait = [[_G.on("main")]] },
    { input = "<A-3>" },
    { wait = [[_G.on("3") and _G.mode() == "t"]] },
    {
      lua = [[vim.wait(500) _G.hold, _G.entered = true, {}]],
      note = "a pty closed right after a resize (TESTS/support/jobs.lua)",
    },
    { input = "exit<CR>" },
    {
      wait = [[_G.ended == 1 and #_G.held == 1]],
      timeout = 8000,
      note = "ended, and not cleaned up yet",
    },
    { input = "echo typed>>typed.txt<CR>", note = "real keys in between" },
    { wait = [[_G.lines("typed.txt") ~= ""]], timeout = 8000 },
    { expect = [[_G.win_of("main") == _G.float and _G.on("main") and _G.mode() == "t"]] },
    {
      expect = [[_G.entered[_G.term("main").bufnr] == 1]],
      note = "the user's autocommands hear of it",
    },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "2,main"]], timeout = 8000 },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.win_of("main") == _G.float and _G.on("main") and _G.mode() == "t"]] },
    { expect = [[_G.win_of("2") == nil]], note = "one takes the window, no second one" },
    { input = "echo more>>typed.txt<CR>" },
    { wait = [[_G.lines("typed.txt") == "typed|more"]], timeout = 8000, note = "each key once" },

    { input = "<A-2>", note = "the terminal that ends is in two windows" },
    { wait = [[_G.on("2") and _G.mode() == "t"]] },
    {
      lua = [[vim.api.nvim_open_win(_G.term("2").bufnr, false, { split = "below", win = _G.home })
      require("terminal").new({ name = "far", layout = "split", focus = false })
      vim.api.nvim_win_close(_G.win_of("far"), true)
      vim.wait(500)
      _G.windows = #vim.api.nvim_list_wins()
      _G.hold, _G.ended = true, 0]],
    },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { expect = [[_G.on("main") and vim.api.nvim_get_current_win() == _G.float]] },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "far,main"]], timeout = 8000 },
    {
      expect = [[#vim.api.nvim_list_wins() == _G.windows - 1 and _G.win_of("far") == nil]],
      note = "one window goes to main, the other one closes",
    },

    {
      lua = [[require("terminal").new({ name = "4" })]],
      note = "in normal mode everything waits for `on_exit`",
    },
    { wait = [[_G.on("4") and _G.ready("4") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<Esc>" },
    { wait = [[_G.mode() == "nt"]] },
    {
      lua = [[vim.wait(500) _G.hold, _G.ended = true, 0 vim.api.nvim_chan_send(_G.term("4").job, "exit\r")]],
    },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { expect = [[_G.on("4") and _G.mode() == "nt"]] },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "far,main" and _G.on("main") and _G.mode() == "nt"]], timeout = 8000 },

    {
      lua = [[require("terminal").new({ name = "5" })]],
      note = "a hidden one ends while main is typed in",
    },
    { wait = [[_G.on("5") and _G.ready("5")]], timeout = 8000 },
    { input = "<Esc><A-1>" },
    { wait = [[_G.on("main") and _G.mode() == "t"]] },
    {
      lua = [[vim.wait(500) _G.hold, _G.ended = true, 0 vim.api.nvim_chan_send(_G.term("5").job, "exit\r")]],
    },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { input = "echo third>>typed.txt<CR>" },
    { wait = [[_G.lines("typed.txt") == "typed|more|third"]], timeout = 8000 },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "far,main" and _G.on("main") and _G.mode() == "t"]], timeout = 8000 },

    {
      lua = [[_G.setup({ on_exit = "close_on_success" })
      require("terminal").new({ name = "6" })]],
      note = "a failed one stays, as `close_on_success` says",
    },
    { wait = [[_G.on("6") and _G.ready("6") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.wait(500) _G.hold, _G.ended = true, 0]] },
    { input = "exit 3<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { lua = [[_G.release() vim.wait(200)]] },
    {
      expect = [[_G.term_any("6").exited == true and vim.api.nvim_get_current_buf() == _G.term_any("6").bufnr]],
    },
    {
      lua = [[vim.cmd("stopinsert") require("terminal").close({ name = "6" }) _G.setup({ on_exit = "close" })]],
    },
    { wait = [[_G.names() == "far,main" and _G.on("main")]], timeout = 8000 },

    {
      lua = [[require("terminal").run(require("terminal.config").get("shell"),
        { direct = true, name = "job", close = "never", layout = "split" })]],
      note = "a `run` that keeps its output",
    },
    { wait = [[_G.on("job") and _G.ready("job") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.wait(500) _G.hold, _G.ended = true, 0]] },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { lua = [[_G.release() vim.wait(200)]] },
    {
      expect = [[_G.term_any("job").exited == true and vim.api.nvim_get_current_buf() == _G.term_any("job").bufnr]],
    },
    {
      lua = [[vim.cmd("stopinsert")
      require("terminal").close({ name = "job" })
      require("terminal").hide({ name = "far" })]],
    },
    { wait = [[_G.names() == "far,main" and _G.win_of("far") == nil]], timeout = 8000 },

    {
      lua = [[require("terminal").open({ name = "main" })
      require("terminal").open({ name = "7", layout = "split", focus = false })]],
      note = "one that is only looked at while main is typed in",
    },
    { wait = [[_G.on("main") and _G.ready("7")]], timeout = 8000 },
    { lua = [[vim.cmd("startinsert")]] },
    { wait = [[_G.mode() == "t"]] },
    {
      lua = [[_G.own = _G.win_of("7")
      vim.wait(500)
      _G.hold, _G.ended = true, 0
      vim.api.nvim_chan_send(_G.term("7").job, "exit\r")]],
    },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    {
      expect = [[vim.api.nvim_win_get_buf(_G.own) == _G.term_any("7").bufnr]],
      note = "has no hurry",
    },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "far,main" and _G.on("main")]], timeout = 8000 },
    { lua = [[require("terminal").hide({ name = "far" })]] },

    {
      lua = [[require("terminal").new({ name = "8" })]],
      note = "an end that cannot be cleaned up yet",
    },
    { wait = [[_G.on("8") and _G.ready("8") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[_G.float = vim.api.nvim_get_current_win() vim.wait(500) _G.hold, _G.ended = true, 0]],
    },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1 and _G.on("main")]], timeout = 8000 },
    { input = "<Esc>" },
    { wait = [[_G.mode() == "nt"]] },
    {
      lua = [[if vim.fn.has("nvim-0.13") == 1 then
        vim.keymap.set("n", "q:", function() _G.release() vim.wait(200) return "" end, { expr = true })
      end]],
      note = "the command-line window refuses the cleanup; in Neovim 0.13 it no longer does, there a text lock stands in",
    },
    { input = "q:" },
    {
      wait = [[vim.fn.getcmdwintype() == ":" or (vim.fn.has("nvim-0.13") == 1 and #_G.held == 0)]],
    },
    { lua = [[_G.release() vim.wait(200)]] },
    { expect = [[_G.term_any("8").exited == true]], note = "it is still there" },
    {
      lua = [[if vim.fn.has("nvim-0.13") == 1 then
        vim.keymap.del("n", "q:")
      else
        vim.api.nvim_input(":q<CR>")
      end]],
    },
    { wait = [[vim.fn.getcmdwintype() == "" and _G.on("main")]] },
    { lua = [[require("terminal").switch(_G.term_any("8").number)]] },
    { wait = [[vim.api.nvim_get_current_buf() == _G.term_any("8").bufnr and _G.mode() == "nt"]] },
    { lua = [[require("terminal").close({ name = "8" })]] },
    {
      wait = [[_G.names() == "far,main" and _G.on("main")]],
      note = "and gives its window away when closed",
    },
    { expect = [[vim.api.nvim_get_current_win() == _G.float]] },

    {
      lua = [[require("terminal").run(require("terminal.config").get("shell"),
        { direct = true, name = "job", close = "always", layout = "split" })]],
      note = "a `run` in a window of its own gives that to nobody, also with one that could take it",
    },
    { wait = [[_G.on("job") and _G.ready("job") and _G.mode() == "t"]], timeout = 8000 },
    { expect = [[_G.win_of("far") == nil]] },
    { lua = [[_G.own = vim.api.nvim_get_current_win() vim.wait(500) _G.hold, _G.ended = true, 0]] },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { expect = [[vim.api.nvim_win_get_buf(_G.own) == _G.term_any("job").bufnr]] },
    { lua = [[_G.release()]] },
    {
      wait = [[_G.names() == "far,main" and not vim.api.nvim_win_is_valid(_G.own)]],
      timeout = 8000,
    },

    {
      lua = [[vim.wait(500)
      require("terminal").close({ name = "main" })
      _G.fake_multiplexer("hello from the pane\n")
      _G.setup()
      require("terminal").open({ name = "far" })
      require("terminal").open({ name = "other", focus = false, layout = "split" })
      require("terminal").hide({ name = "other" })
      vim.cmd("startinsert")]],
      note = "one that is typed in is pinned",
    },
    { wait = [[_G.on("far") and _G.ready("other") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[vim.wait(500) require("terminal").pin({ name = "far", backend = "wezterm", layout = "split" })]],
    },
    { wait = [[_G.term("far").backend == "wezterm"]], timeout = 8000 },
    { expect = [[_G.win_of("other") == nil]], note = "nothing comes up in its place" },
    {
      lua = [[require("terminal").close({ name = "other" })
      vim.api.nvim_set_current_win(_G.home)
      require("terminal").open()]],
      note = "the last one beside a pinned one, which has no place in the window",
    },
    {
      wait = [[_G.term("far").backend == "wezterm" and _G.on("main") and _G.ready("main") and _G.mode() == "t"]],
      timeout = 8000,
    },
    {
      lua = [[_G.float = vim.api.nvim_get_current_win() vim.wait(500) _G.hold, _G.ended = true, 0]],
    },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    {
      input = "x",
      note = "here Neovim closes it at the key, as it does with every ended terminal",
    },
    {
      wait = [[not vim.api.nvim_win_is_valid(_G.float) and vim.api.nvim_get_current_win() == _G.home]],
    },
    { lua = [[_G.release() vim.wait(200)]] },
    {
      expect = [[_G.names() == "far" and _G.term("far").backend == "wezterm" and _G.mode() == "n"]],
    },
    { expect = [[vim.v.errmsg == ""]] },
  },
}
