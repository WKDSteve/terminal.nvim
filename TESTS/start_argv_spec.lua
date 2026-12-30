---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/start_argv_spec.lua -- the start_argv and is_installed wrappers over lib.nvim.cross.executable:
-- a bare program name is resolved on $PATH (never the current folder on Windows), with a fallback for an
-- older lib.nvim that has neither helper.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local start_argv = require("terminal.utils.start_argv")
local is_installed = require("terminal.utils.is_installed")

local LIB = "lib.nvim.cross.executable"

describe("terminal.utils.start_argv", function()
  local saved
  before_each(function()
    saved = package.loaded[LIB]
  end)
  after_each(function()
    package.loaded[LIB] = saved
  end)

  it("resolves the program through lib.nvim.cross.executable.argv", function()
    package.loaded[LIB] = {
      argv = function(argv)
        local out = vim.deepcopy(argv)
        out[1] = "C:/tools/" .. argv[1]
        return out
      end,
    }
    assert.same({ "C:/tools/gh", "run", "list" }, start_argv({ "gh", "run", "list" }))
  end)

  it("leaves the argv unchanged when lib.nvim has no argv resolver (older lib)", function()
    package.loaded[LIB] = {} -- a lib.nvim without cross.executable.argv
    assert.same({ "gh", "run", "list" }, start_argv({ "gh", "run", "list" }))
  end)
end)

describe("terminal.utils.is_installed", function()
  local saved
  before_each(function()
    saved = package.loaded[LIB]
  end)
  after_each(function()
    package.loaded[LIB] = saved
  end)

  it("asks lib.nvim.cross.executable.installed, not a file of the current folder", function()
    local asked
    package.loaded[LIB] = {
      installed = function(name)
        asked = name
        return false
      end,
    }
    local saved_exec = vim.fn.executable
    vim.fn.executable = function()
      return 1
    end -- a planted file of the current folder would say yes
    local ok = is_installed("wezterm")
    vim.fn.executable = saved_exec
    assert.equals("wezterm", asked)
    assert.is_false(ok)
  end)

  it("falls back to executable() when lib.nvim has no installed check (older lib)", function()
    package.loaded[LIB] = {} -- a lib.nvim without cross.executable.installed
    local saved_exec = vim.fn.executable
    vim.fn.executable = function(n)
      return n == "there" and 1 or 0
    end
    local yes, no = is_installed("there"), is_installed("gone")
    vim.fn.executable = saved_exec
    assert.is_true(yes)
    assert.is_false(no)
  end)
end)
