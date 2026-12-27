---@diagnostic disable: undefined-field, redundant-parameter, duplicate-set-field
-- TESTS/clear_key_spec.lua -- the clear key presses Enter the way the shell of the OS reads it,
-- and never the one that would run what is already typed at the prompt.
--
-- No process is started: `chansend` is a double.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe("the clear key", function()
  local IS_WINDOWS = "lib.nvim.cross.platform.is_windows"
  local saved, typed

  before_each(function()
    saved = { chansend = vim.fn.chansend, is_windows = package.loaded[IS_WINDOWS] }
    vim.fn.chansend = function(_, data)
      typed[#typed + 1] = data
      return 1
    end
    vim.b.terminal_job_id = 1
  end)

  after_each(function()
    vim.fn.chansend, package.loaded[IS_WINDOWS] = saved.chansend, saved.is_windows
    vim.b.terminal_job_id = nil
  end)

  local function press(windows, shell)
    package.loaded[IS_WINDOWS] = function()
      return windows
    end
    require("terminal").setup({ shell = shell, keymaps = { clear = "<A-l>" } })
    typed = {}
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

  it("kills the line first in a shell with Unix line editing", function()
    assert.same({ "\5\21clear\r" }, (press(true, "bash")))
    assert.same({ { "\5\21clear", "" } }, (press(false, "bash")))
    assert.same({ { "\5\21cls", "" } }, (press(false, "pwsh")))
  end)
end)
