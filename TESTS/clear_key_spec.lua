---@diagnostic disable: undefined-field, redundant-parameter, duplicate-set-field
-- TESTS/clear_key_spec.lua -- the clear key presses Enter the way the shell of the OS reads it,
-- and never the one that would run what is already typed at the prompt.
--
-- The key is pressed in a real terminal (a job that only stays alive); `chansend` is a double, so
-- nothing is typed into it.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")

describe("the clear key", function()
  local IS_WINDOWS = "lib.nvim.cross.platform.is_windows"
  local saved, typed, targets, job

  before_each(function()
    saved = { chansend = vim.fn.chansend, is_windows = package.loaded[IS_WINDOWS] }
    vim.fn.chansend = function(chan, data)
      typed[#typed + 1] = data
      targets[#targets + 1] = chan
      return 1
    end
    vim.cmd("new")
    job = vim.fn.jobstart(jobs.sleeper(), { term = true })
    -- the deprecated variable is not what the key reads
    vim.b.terminal_job_id = nil
  end)

  after_each(function()
    vim.fn.chansend, package.loaded[IS_WINDOWS] = saved.chansend, saved.is_windows
    vim.fn.jobstop(job)
    vim.cmd("bwipeout!")
  end)

  local function press(windows, shell)
    package.loaded[IS_WINDOWS] = function()
      return windows
    end
    require("terminal").setup({ shell = shell, keymaps = { clear = "<A-l>" } })
    typed, targets = {}, {}
    vim.fn.maparg("<A-l>", "t", false, true).callback()
    local sent_at_once = #typed
    vim.wait(400, function()
      return false
    end, 10)
    return typed, sent_at_once
  end

  it("empties the line with a lone Esc before cls and CR on Windows", function()
    for _, shell in ipairs({ "cmd.exe", "pwsh" }) do
      local all, at_once = press(true, shell)
      assert.same({ "\27", "cls\r" }, all, shell)
      assert.equals(1, at_once, shell)
    end
  end)

  it("types into the channel of the current terminal", function()
    press(true, "cmd.exe")
    assert.same({ job, job }, targets)
    press(false, "bash")
    assert.same({ job }, targets)
  end)

  it("types nothing in a buffer without a channel", function()
    vim.cmd("new")
    local all = press(false, "bash")
    vim.cmd("bwipeout!")
    assert.same({}, all)
  end)

  it("does nothing in a terminal whose process has ended", function()
    vim.cmd("new")
    local ended = vim.fn.jobstart(jobs.exit_with(0), { term = true })
    assert.is_true(jobs.wait(function()
      return vim.fn.jobwait({ ended }, 0)[1] ~= -1
    end))
    assert.equals(ended, vim.bo.channel)
    -- the real one: it raises on the closed channel
    vim.fn.chansend = saved.chansend
    assert.is_false((pcall(vim.fn.chansend, ended, "x")))
    for _, windows in ipairs({ true, false }) do
      local ok, err = pcall(press, windows, windows and "cmd.exe" or "bash")
      assert.is_true(ok, err)
    end
    vim.cmd("bwipeout!")
  end)

  it("kills the line first in a shell with Unix line editing", function()
    assert.same({ "\5\21clear\r" }, (press(true, "bash")))
    assert.same({ { "\5\21clear", "" } }, (press(false, "bash")))
    assert.same({ { "\5\21cls", "" } }, (press(false, "pwsh")))
  end)
end)
