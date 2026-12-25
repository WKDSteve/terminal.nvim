-- Bindings checklist: a second terminal ends before the plugin has cleaned up the first one. The window must not go
-- back to the first one, which has ended and is only waiting for its `on_exit`. The sheet holds that back.
return {
  id = "terminal.two-exits",
  feature = "terminal.tabs",
  title = "terminal.nvim: two shells end right after each other, the window goes to a third one that lives",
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
    { wait = [[_G.on("main") and _G.mode() == "t"]], timeout = 8000 },
    { input = "exit<CR>", note = "main ends too, before the plugin has cleaned up 3" },
    { wait = [[_G.ended == 2 and #_G.held == 2]], timeout = 8000 },
    {
      expect = [[_G.on("2") and _G.win_of("2") == _G.float]],
      note = "2 takes the window, not the ended 3",
    },
    { lua = [[_G.release()]] },
    { wait = [[_G.names() == "2"]], timeout = 8000 },
    { expect = [[_G.win_of("2") == _G.float and _G.on("2") and _G.mode() == "t"]] },
  },
}
