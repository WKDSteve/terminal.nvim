---@diagnostic disable: undefined-field, redundant-parameter, duplicate-set-field
-- TESTS/clear_key_spec.lua -- the clear key presses Enter the way the shell of the OS reads it.
--
-- No process is started: `chansend` is a double.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe("the clear key", function()
  local IS_WINDOWS = "lib.nvim.cross.platform.is_windows"
  local saved, typed

  before_each(function()
    saved = { chansend = vim.fn.chansend, is_windows = package.loaded[IS_WINDOWS] }
    vim.fn.chansend = function(_, data)
      typed = data
      return 1
    end
    vim.b.terminal_job_id = 1
  end)

  after_each(function()
    vim.fn.chansend, package.loaded[IS_WINDOWS] = saved.chansend, saved.is_windows
    vim.b.terminal_job_id = nil
  end)

  local function press(windows)
    package.loaded[IS_WINDOWS] = function()
      return windows
    end
    require("terminal").setup({ shell = "cmd.exe", keymaps = { clear = "<A-l>" } })
    typed = nil
    vim.fn.maparg("<A-l>", "t", false, true).callback()
    return typed
  end

  it("ends the word with CR on Windows", function()
    assert.equals("cls\r", press(true))
  end)

  it("ends it with a line end elsewhere", function()
    assert.same({ "cls", "" }, press(false))
  end)
end)
