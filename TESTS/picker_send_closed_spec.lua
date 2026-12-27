---@diagnostic disable: undefined-field, redundant-parameter, duplicate-set-field
-- TESTS/picker_send_closed_spec.lua -- the picker's "send a line" does not start a shell for a
-- terminal that was closed while the prompt was open.
--
-- No process is started: `jobstart` and `nvim_chan_send` are doubles.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe("picker send to a terminal closed meanwhile", function()
  local terminal = require("terminal")
  local saved, started, typed

  before_each(function()
    started, typed = 0, {}
    saved = {
      jobstart = vim.fn.jobstart,
      jobwait = vim.fn.jobwait,
      chan_send = vim.api.nvim_chan_send,
    }
    vim.fn.jobstart = function()
      started = started + 1
      return 4242
    end
    vim.fn.jobwait = function()
      return { 0 }
    end
    vim.api.nvim_chan_send = function(_, data)
      typed[#typed + 1] = data
    end
    terminal.setup({ ask = { enable = false } })
    assert.is_truthy(terminal.open({ name = "repl" }))
  end)

  after_each(function()
    terminal.close({ name = "repl" })
    vim.fn.jobstart, vim.fn.jobwait = saved.jobstart, saved.jobwait
    vim.api.nvim_chan_send = saved.chan_send
  end)

  it("sends nothing and starts nothing", function()
    local answered = false
    terminal.pick({
      engine = "select",
      select = function(items, _, on_choice)
        on_choice(type(items[1]) == "string" and "send a line" or items[1])
      end,
      input = function(_, on_confirm)
        assert.is_true((terminal.close({ name = "repl" })))
        answered = true
        on_confirm("drop table users;")
      end,
    })
    assert.is_true(answered)
    assert.equals(1, started)
    assert.same({}, typed)
  end)
end)
