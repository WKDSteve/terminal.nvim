---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/starts_by_path_spec.lua -- the start sites honour terminal.utils.start_argv / is_installed, so a bare
-- program name ("gh", "wezterm", "tmux") is resolved on $PATH and never taken from the current folder on Windows.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local LIB = "lib.nvim.cross.executable"

--- A lib.nvim.cross.executable whose `argv` tags argv[1], so a wrap is visible.
local function tag_argv()
  return {
    argv = function(argv)
      local out = vim.deepcopy(argv)
      out[1] = "RESOLVED:" .. argv[1]
      return out
    end,
  }
end

describe("terminal.core.exec resolves argv through start_argv", function()
  local saved_lib, saved_system
  before_each(function()
    saved_lib, saved_system = package.loaded[LIB], vim.system
    package.loaded[LIB] = tag_argv()
  end)
  after_each(function()
    package.loaded[LIB], vim.system = saved_lib, saved_system
  end)

  it("run resolves argv[1] before handing it to vim.system", function()
    local seen
    vim.system = function(argv)
      seen = argv
      return {
        wait = function()
          return { code = 0, stdout = "", stderr = "" }
        end,
      }
    end
    require("terminal.core.exec").run({ "wezterm", "cli", "list" })
    assert.same({ "RESOLVED:wezterm", "cli", "list" }, seen)
  end)
end)

describe("terminal.repos default executor resolves gh through start_argv", function()
  local saved_lib, saved_system
  before_each(function()
    saved_lib, saved_system = package.loaded[LIB], vim.system
    package.loaded[LIB] = tag_argv()
  end)
  after_each(function()
    package.loaded[LIB], vim.system = saved_lib, saved_system
  end)

  it("starts gh by its resolved name, never a gh of the current folder", function()
    local seen
    vim.system = function(argv)
      seen = argv
      return {
        wait = function()
          return { code = 0 }
        end,
      }
    end
    require("terminal.repos").default_exec({ "gh", "run", "list" }, "/proj", function() end)
    assert.equals("RESOLVED:gh", seen[1])
  end)
end)

describe("the backend availability honours is_installed", function()
  local saved_lib, saved_exec
  before_each(function()
    saved_lib, saved_exec = package.loaded[LIB], vim.fn.executable
    package.loaded[LIB] = {
      installed = function()
        return false
      end,
    } -- not installed...
    vim.fn.executable = function()
      return 1
    end -- ...though a file of the current folder would say yes
  end)
  after_each(function()
    package.loaded[LIB], vim.fn.executable = saved_lib, saved_exec
  end)

  it("wezterm is not available when is_installed says no", function()
    local ok, why = require("terminal.backends.wezterm").available({ WEZTERM_PANE = "0" })
    assert.is_false(ok)
    assert.truthy(why:find("PATH", 1, true))
  end)

  it("tmux is not available when is_installed says no", function()
    local ok = require("terminal.backends.tmux").available({ TMUX = "/tmp/s", TMUX_PANE = "%0" })
    assert.is_false(ok)
  end)
end)
