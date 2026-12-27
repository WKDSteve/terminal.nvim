---@diagnostic disable: need-check-nil, undefined-field
-- TESTS/first_word_spec.lua -- a terminal name with a blank typed without a backslash.
--
-- `:Terminal close my server` used to act on the terminal "my" (and `send line my server
-- --exec` to run the line there). Either the whole name arrives or the command is refused.
-- `send`, `open`, `toggle`, `hide` and `close` are doubles: no job is started, typed into or
-- stopped.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local VERBS = {
  { verb = "send", line = "Terminal send line %s --exec" },
  { verb = "close", line = "Terminal close %s" },
  { verb = "hide", line = "Terminal hide %s" },
  { verb = "open", line = "Terminal open %s" },
  { verb = "toggle", line = "Terminal toggle %s" },
}

describe("a terminal name is never cut at its first blank", function()
  local terminal, real, calls, real_notify

  ---@param verb string
  ---@return fun(a: any, b: any): boolean
  local function double(verb)
    return function(a, b)
      -- `send(text, target)`, the others `(target)`
      local target = verb == "send" and b or a
      calls[#calls + 1] = { verb = verb, name = target and target.name }
      return true
    end
  end

  before_each(function()
    terminal = require("terminal")
    terminal.setup({})
    real, calls = {}, {}
    for _, v in ipairs(VERBS) do
      real[v.verb] = terminal[v.verb]
      terminal[v.verb] = double(v.verb)
    end
    real_notify = vim.notify
    vim.notify = function() end
  end)

  after_each(function()
    for verb, fn in pairs(real) do
      terminal[verb] = fn
    end
    vim.notify = real_notify
  end)

  for _, v in ipairs(VERBS) do
    it(v.verb .. ": one word and an escaped blank arrive as typed", function()
      vim.cmd(v.line:format("build"))
      vim.cmd(v.line:format([[my\ server]]))
      assert.same(
        { { verb = v.verb, name = "build" }, { verb = v.verb, name = "my server" } },
        calls
      )
    end)

    it(v.verb .. ": an unescaped blank reaches the whole name or nothing", function()
      -- a refusal may raise, so the line is run protected
      pcall(vim.cmd, v.line:format("my server"))
      assert.is_true(#calls <= 1, "at most one call")
      if calls[1] then
        assert.equals("my server", calls[1].name)
      end
    end)
  end
end)
