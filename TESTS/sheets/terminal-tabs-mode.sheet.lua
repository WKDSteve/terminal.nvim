-- Bindings checklist: the mode when the terminal on the screen ends and the one used before it appears. Terminal mode
-- goes on, also in a Neovim before 0.11.6, which leaves it when an event deletes the terminal that was typed in; normal
-- mode and another window stay as they are.
return {
  id = "terminal.tabs-mode",
  feature = "terminal.tabs",
  title = "terminal.nvim: the mode when a terminal ends and another one takes its window",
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
      _G.left = 0
      vim.api.nvim_create_autocmd("TermLeave", {
        callback = function()
          _G.left = _G.left + 1
        end,
      })
      -- the shell of a terminal ends without a key
      _G.finish = function(name)
        vim.api.nvim_chan_send(_G.term(name).job, "exit\r")
      end]],
    },
    { keys = "<A-h>", note = "the first terminal" },
    { wait = [[_G.ready("main")]], timeout = 8000 },
    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[vim.wait(500)]],
      note = "a pty closed right after a resize (TESTS/support/jobs.lua)",
    },
    { input = "exit<CR>", note = "this Neovim as it is" },
    { wait = [[_G.names() == "main" and _G.on("main") and _G.mode() == "t"]], timeout = 8000 },

    { input = "<A-+>", note = "a terminal that ends while its output is read" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<Esc>" },
    { wait = [[_G.mode() == "nt"]] },
    { lua = [[vim.wait(500) _G.finish("2")]] },
    { wait = [[_G.names() == "main" and _G.on("main")]], timeout = 8000 },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "nt"]], note = "normal mode stays normal mode" },

    { input = "<A-+>", note = "a terminal that ends while the cursor is in another window" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.api.nvim_set_current_win(_G.home)]] },
    { wait = [[_G.mode() == "n"]] },
    { lua = [[vim.wait(500) _G.finish("2")]] },
    { wait = [[_G.names() == "main" and _G.win_of("main") ~= nil]], timeout = 8000 },
    { lua = [[vim.wait(200)]] },
    {
      expect = [[vim.api.nvim_get_current_win() == _G.home and _G.mode() == "n"]],
      note = "it stays there",
    },

    {
      lua = [[-- What a Neovim before 0.11.6 does: the mode ends with the event that deleted the buffer.
      local has, delete = vim.fn.has, vim.api.nvim_buf_delete
      vim.fn.has = function(what)
        return what == "nvim-0.11.6" and 0 or has(what)
      end
      vim.api.nvim_buf_delete = function(buf, opts)
        local terminal = vim.bo[buf].buftype == "terminal" and _G.mode() == "t"
        delete(buf, opts)
        if terminal then
          vim.cmd("stopinsert")
          if _G.after then
            vim.schedule(_G.after)
          end
        end
      end]],
      note = "from here on like an older Neovim",
    },
    { input = "<A-h>" },
    { wait = [[_G.on("main") and _G.mode() == "t"]] },
    { input = "<A-+>" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[vim.wait(500) _G.left = 0]] },
    { input = "exit<CR>" },
    { wait = [[_G.names() == "main" and _G.on("main") and _G.left == 1]], timeout = 8000 },
    { wait = [[_G.mode() == "t"]], note = "terminal mode was left, and is on again" },
    { input = "echo main>main.txt<CR>", note = "it takes what is typed" },
    { wait = [[_G.wrote("main.txt", "main")]], timeout = 8000 },
    { input = "<Esc>", note = "and is left by the user as ever" },
    { wait = [[_G.mode() == "nt"]] },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "nt"]] },

    { input = "<A-+>", note = "closed by a call, not by its shell" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[vim.wait(500) _G.left = 0 vim.schedule(function() require("terminal").close({ name = "2" }) end)]],
    },
    { wait = [[_G.names() == "main" and _G.on("main") and _G.left == 1]], timeout = 8000 },
    { wait = [[_G.mode() == "t"]] },

    { input = "<A-+>", note = "closed by a key in terminal mode, which does not end the mode" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    {
      lua = [[_G.stop = vim.cmd
      vim.keymap.set("t", "<F5>", function()
        vim.cmd = setmetatable({}, { __index = _G.stop, __call = function(_, c) if c ~= "stopinsert" then _G.stop(c) end end })
        require("terminal").close({ name = "2" })
        vim.cmd = _G.stop
      end)
      vim.wait(500)]],
    },
    { input = "<F5>" },
    { wait = [[_G.names() == "main" and _G.on("main") and _G.mode() == "t"]], timeout = 8000 },
    { input = "<Esc>", note = "so the next <Esc> is the user's" },
    { wait = [[_G.mode() == "nt"]] },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "nt"]] },

    { input = "<A-+>", note = "the cursor goes elsewhere right after the end" },
    { wait = [[_G.on("2") and _G.ready("2") and _G.mode() == "t"]], timeout = 8000 },
    { lua = [[_G.after = function() vim.api.nvim_set_current_win(_G.home) end vim.wait(500)]] },
    { input = "exit<CR>" },
    {
      wait = [[_G.names() == "main" and vim.api.nvim_get_current_win() == _G.home]],
      timeout = 8000,
    },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "n"]], note = "no mode is switched on there" },

    {
      lua = [[_G.after = nil
      _G.setup({ on_exit = "keep" })
      require("terminal").new({ name = "a" })
      require("terminal").new({ name = "b" })]],
      note = "the one that appears ends in the same moment",
    },
    {
      wait = [[_G.on("b") and _G.ready("a") and _G.ready("b") and _G.mode() == "t"]],
      timeout = 8000,
    },
    {
      lua = [[vim.wait(500)
      _G.after = function()
        local job = _G.term("a").job
        vim.fn.jobstop(job)
        vim.fn.jobwait({ job }, 5000)
      end
      vim.schedule(function() require("terminal").close({ name = "b" }) end)]],
    },
    { wait = [[_G.names() == "a,main" and _G.term("a") == nil]], timeout = 8000 },
    { lua = [[vim.wait(200)]] },
    { expect = [[_G.mode() == "nt"]], note = "a key in terminal mode would delete it" },
  },
}
