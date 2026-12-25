-- Bindings checklist: a terminal that stays after its end keeps its output. In terminal mode Neovim deletes the buffer of
-- an ended terminal at the next key, so that mode ends with the job and does not come back in there. The `on_exit` of the
-- jobs is held back where a key has to come between `TermClose` and it.
return {
  id = "terminal.run-keeps-output",
  feature = "terminal.send",
  title = "terminal.nvim: a run that stays after its end is not deleted by the next key",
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
      _G.ended, _G.held = 0, {}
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
      end
      -- a shell as the job of a run, which ends when the sheet says so
      _G.run = function(name, close, opts)
        require("terminal").run(
          require("terminal.config").get("shell"),
          vim.tbl_extend("force", { direct = true, name = name, close = close, layout = "split" }, opts or {})
        )
      end
      _G.in_buffer = function(name)
        local h = _G.term_any(name)
        return h ~= nil and vim.api.nvim_get_current_buf() == h.bufnr
      end
      -- ended, with its output, and nobody is in terminal mode in it
      _G.kept = function(name)
        local h = _G.term_any(name)
        return h ~= nil and h.exited == true and _G.text(name):find("precious", 1, true) ~= nil
          and not (_G.in_buffer(name) and _G.mode() ~= "nt")
      end
      _G.arm = function()
        vim.wait(500)
        _G.hold, _G.ended = true, 0
      end]],
    },
    { keys = "<A-h>", note = "a shell to come from" },
    { wait = [[_G.on("main") and _G.ready("main") and _G.mode() == "t"]], timeout = 8000 },

    { lua = [[_G.run("job", "never")]], note = "it ends while somebody types in it" },
    { wait = [[_G.on("job") and _G.ready("job") and _G.mode() == "t"]], timeout = 8000 },
    { input = "echo precious<CR>" },
    { wait = [[select(2, _G.text("job"):gsub("precious", "")) >= 2]], timeout = 8000 },
    { lua = [[_G.arm()]] },
    { input = "exit<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { input = "x", note = "a key before the plugin's `on_exit`" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.in_buffer("job") and _G.mode() == "nt"]] },
    { input = "ix", note = "and one that starts terminal mode, with another right behind it" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.in_buffer("job") and _G.mode() == "nt"]] },
    { lua = [[_G.release() vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "x", note = "keys after it" },
    { input = "ix" },
    { input = "ax" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },

    { input = "<A-h>", note = "hide it, and come back: by its number" },
    { wait = [[not _G.in_buffer("job")]] },
    { lua = [[_G.number = _G.term_any("job").number vim.api.nvim_set_current_win(_G.home)]] },
    { input = "2<A-h>" },
    { wait = [[_G.number == 2 and _G.in_buffer("job")]] },
    { input = "ix" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "<A-h>" },
    { lua = [[require("terminal").open({ name = "main" })]] },
    { wait = [[_G.on("main")]] },
    { lua = [[vim.cmd("startinsert")]] },
    { wait = [[_G.mode() == "t"]] },
    { input = "<A-2>x", note = "by a digit in terminal mode, with a key right behind it" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "<A-1>" },
    {
      wait = [[_G.on("main") and _G.mode() == "t"]],
      note = "terminal mode is there again in a live one",
    },
    { input = "<A-n>x", note = "by next" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "<A-1>" },
    { wait = [[_G.on("main") and _G.mode() == "t"]] },
    { input = "<A-?>", note = "from the overview" },
    { wait = [[vim.bo.filetype == "terminal-overview"]] },
    { input = "2x" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "<A-1>" },
    { wait = [[_G.on("main") and _G.mode() == "t"]] },
    {
      lua = [[vim.api.nvim_open_win(_G.term_any("job").bufnr, false, { split = "above", win = _G.home })
      _G.job_win = vim.fn.bufwinid(_G.term_any("job").bufnr)
      vim.keymap.set("t", "<F5>", function() vim.api.nvim_set_current_win(_G.job_win) end)]],
      note = "by a mapping of the user that only changes the window",
    },
    { input = "<F5>x" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { keys = ":Terminal close job<CR>", note = "closed on purpose it goes" },
    { wait = [[_G.term_any("job") == nil]], timeout = 8000 },

    {
      lua = [[pcall(vim.cmd, "stopinsert") vim.api.nvim_set_current_win(_G.home) vim.cmd("silent! only") _G.run("job", "success")]],
      note = "a failed one with `close = success`",
    },
    { wait = [[_G.on("job") and _G.ready("job") and _G.mode() == "t"]], timeout = 8000 },
    { input = "echo precious<CR>" },
    { wait = [[select(2, _G.text("job"):gsub("precious", "")) >= 2]], timeout = 8000 },
    { lua = [[_G.arm()]] },
    { input = "exit 3<CR>" },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    { input = "xix" },
    { lua = [[_G.release() vim.wait(200)]] },
    { expect = [[_G.kept("job") and _G.in_buffer("job")]] },
    { input = "<A-?>" },
    { wait = [[vim.bo.filetype == "terminal-overview"]] },
    { input = "x", note = "x in the overview closes it" },
    { wait = [[_G.term_any("job") == nil]], timeout = 8000 },
    { input = "q" },

    {
      lua = [[vim.cmd("stopinsert") vim.api.nvim_set_current_win(_G.home) vim.cmd("silent! only")
      require("terminal").open({ name = "main" })
      _G.run("job", "never", { focus = false })]],
      note = "it ends in another window while main is typed in",
    },
    { wait = [[_G.on("main") and _G.ready("job")]], timeout = 8000 },
    { lua = [[vim.cmd("startinsert")]] },
    { wait = [[_G.mode() == "t"]] },
    {
      lua = [[vim.api.nvim_chan_send(_G.term("job").job, "echo precious\r") _G.arm()
      vim.api.nvim_chan_send(_G.term("job").job, "exit\r")]],
    },
    { wait = [[_G.ended == 1 and #_G.held == 1]], timeout = 8000 },
    {
      input = "echo later>>typed.txt<CR>",
      note = "(`echo on` is a command of its own in cmd.exe)",
    },
    { wait = [[_G.lines("typed.txt") == "later"]], timeout = 8000 },
    { lua = [[_G.release() vim.wait(200)]] },
    {
      expect = [[_G.on("main") and _G.mode() == "t" and _G.kept("job")]],
      note = "the mode goes on there",
    },

    {
      lua = [[vim.cmd("stopinsert") require("terminal").close({ name = "job" })
      _G.run("job", "never", { focus = false })
      vim.api.nvim_set_current_win(_G.home)]],
      note = "it ends while a file is written in",
    },
    {
      wait = [[_G.ready("job") and vim.api.nvim_get_current_win() == _G.home and _G.mode() == "n"]],
      timeout = 8000,
    },
    { input = "iab" },
    { wait = [[_G.mode() == "i"]] },
    { lua = [[vim.wait(500) _G.ended = 0 vim.api.nvim_chan_send(_G.term("job").job, "exit\r")]] },
    { wait = [[_G.ended == 1 and _G.term_any("job").exited == true]], timeout = 8000 },
    { input = "c" },
    { lua = [[vim.wait(200)]] },
    {
      expect = [[_G.mode() == "i" and vim.api.nvim_get_current_line() == "abc"]],
      note = "insert mode goes on",
    },
    {
      lua = [[vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.term_any("job").bufnr)) vim.api.nvim_set_current_win(_G.home)]],
      note = "also when a script looks into the ended terminal and comes back",
    },
    { input = "d" },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "i" and vim.api.nvim_get_current_line() == "abcd"]] },
  },
}
