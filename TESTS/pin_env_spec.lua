---@diagnostic disable: undefined-field, redundant-parameter, duplicate-set-field, missing-return, missing-fields, need-check-nil
-- TESTS/pin_env_spec.lua -- `pin` never starts a command again without the `env` it was run with.
--
-- No process is started: `jobstart` and the multiplexer are doubles.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe("pin of a run with an env of its own", function()
  local terminal = require("terminal")
  local saved, handle

  before_each(function()
    saved = { jobstart = vim.fn.jobstart, jobwait = vim.fn.jobwait }
    vim.fn.jobstart = function()
      return 4242
    end
    vim.fn.jobwait = function()
      return { 0 }
    end
    terminal.setup({ ask = { enable = false } })
    local ok, err
    ok, err, handle = terminal.run({ "deploy" }, { direct = true, env = { DRY_RUN = "1" } })
    assert.is_nil(err)
    assert.is_true(ok)
  end)

  after_each(function()
    terminal.close({ name = handle.name })
    vim.fn.jobstart, vim.fn.jobwait = saved.jobstart, saved.jobwait
  end)

  it("is refused by a multiplexer that cannot pass it on, and leaves the terminal", function()
    local ran, vacated, failed = {}, 0, nil
    local wezterm = require("terminal.backends.wezterm").new(
      require("terminal.core.registry").new(),
      function(argv)
        ran[#ran + 1] = argv[3]
        return { code = 0, stdout = argv[3] == "list" and "[]" or "9", stderr = "" }
      end,
      "1"
    )
    local pinned = require("terminal.pin").run({
      backend = function() end,
      resolve = function()
        return handle.name, handle.cwd, handle.root
      end,
      find_live = function()
        return handle
      end,
      multiplexer = function()
        return wezterm
      end,
      build_spec = function(name, cwd, root, extra)
        return { name = name, cwd = cwd, root = root, layout = extra.layout }
      end,
      with_rerun = function() end,
      vacate = function()
        vacated = vacated + 1
        return true
      end,
      fail = function(err)
        failed = err
      end,
      state = { backends = {} },
    }, nil, { backend = "wezterm" })
    assert.is_false(pinned)
    assert.is_truthy(failed:find("environment variables", 1, true))
    assert.equals(0, vacated)
    assert.same({}, ran)
  end)
end)
