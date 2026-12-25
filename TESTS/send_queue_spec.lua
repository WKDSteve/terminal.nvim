---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/send_queue_spec.lua -- `send` to a multiplexer pane does not wait, and keeps the order.
--
-- No process is started: `exec.run` (the blocking runner) is the fake `wezterm cli`, `exec.spawn`
-- (the runner that does not block) keeps every callback until the spec answers it. What is counted
-- is calls and their order, not time.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local exec = require("terminal.core.exec")
local fake = dofile(
  (debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/fakes.lua"
).wezterm

describe("terminal: send to a pane", function()
  local terminal, state, spawned, warnings, posted
  local saved = {}
  local group = vim.api.nvim_create_augroup("TerminalSendQueueSpec", { clear = true })

  local function sent_blocking()
    return #vim.tbl_filter(function(c)
      return c.argv[1] == "send-text"
    end, state.calls)
  end

  --- Answer delivery `i` and let what it schedules (the notification) run.
  local function answer(i, code)
    spawned[i].on_done({ code = code or 0, stdout = "", stderr = code and "timed out" or "" })
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    vim.wait(1000, function()
      return drained
    end)
  end

  before_each(function()
    saved.run, saved.spawn = exec.run, exec.spawn
    saved.notify, saved.executable = vim.notify, vim.fn.executable
    saved.pane = vim.env.WEZTERM_PANE
    vim.env.WEZTERM_PANE = "7"
    local runner
    runner, state = fake()
    spawned, warnings, posted = {}, {}, {}
    exec.run = runner
    exec.spawn = function(argv, opts, on_done)
      spawned[#spawned + 1] = { argv = argv, opts = opts, on_done = on_done }
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      warnings[#warnings + 1] = msg
    end
    vim.fn.executable = function(name)
      return name == "wezterm" and 1 or saved.executable(name)
    end
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = "TerminalCommandPost",
      callback = function(ev)
        posted[#posted + 1] = ev.data.command
      end,
    })
    terminal = require("terminal")
    terminal.setup({
      backend = "wezterm",
      layout = "vsplit",
      shell = { "pwsh" },
      commands = false,
      keymaps = { preset = false },
      status = { enable = false },
    })
  end)

  after_each(function()
    vim.api.nvim_clear_autocmds({ group = group })
    exec.run, exec.spawn = saved.run, saved.spawn
    vim.notify, vim.fn.executable = saved.notify, saved.executable
    vim.env.WEZTERM_PANE = saved.pane
  end)

  local function text_of(i)
    return (spawned[i].opts.stdin:gsub("[\r\n]+$", ""))
  end

  it(
    "starts one delivery at a time, in order, and a failed one does not hold up the next",
    function()
      assert.is_true((terminal.send("a", { newline = true })))
      assert.is_true((terminal.send("b", { newline = true })))
      assert.is_true((terminal.send("c", { newline = true })))
      assert.equals(0, sent_blocking(), "nothing waited for")
      assert.equals(1, #spawned, "only the first is under way")
      assert.equals("a", text_of(1))
      assert.equals("send-text", spawned[1].argv[3])
      assert.is_number(spawned[1].opts.timeout)
      assert.same({}, posted, "not executed before it is delivered")

      answer(1)
      assert.equals(2, #spawned)
      assert.equals("b", text_of(2))
      answer(2, 124)
      assert.equals(3, #spawned, "the timeout of b does not stop c")
      assert.equals("c", text_of(3))
      answer(3)

      assert.same({ "a", "c" }, posted)
      assert.equals(1, #warnings)
      assert.truthy(warnings[1]:find("timed out", 1, true), warnings[1])
    end
  )

  it("drops what waits for a terminal that was closed, and says so", function()
    terminal.send("d", { name = "one" })
    terminal.send("e", { name = "one" })
    terminal.send("f", { name = "two" })
    assert.equals(1, #spawned)
    assert.is_true((terminal.close({ name = "one" })))
    answer(1)
    assert.equals(2, #spawned, "e is dropped, f goes on")
    assert.equals("f", text_of(2))
    assert.equals(1, #warnings)
    assert.truthy(warnings[1]:find("closed", 1, true), warnings[1])
    answer(2)
  end)

  describe("a text that waited", function()
    local home

    --- `first` is under way, `late` waits; `meanwhile` happens before its turn comes.
    local function wait_while(meanwhile)
      terminal.send("first")
      terminal.send("late")
      assert.equals(1, #spawned)
      meanwhile()
      answer(1)
    end

    local function dropped()
      assert.equals(1, #spawned, "the late text is not typed")
      assert.equals(1, #warnings)
      assert.truthy(warnings[1]:find("not sent", 1, true), warnings[1])
    end

    local function delivered()
      assert.equals(2, #spawned)
      assert.equals("late", text_of(2))
      answer(2)
      assert.same({}, warnings)
    end

    before_each(function()
      vim.cmd("silent! only | new")
      home = vim.api.nvim_get_current_win()
    end)

    after_each(function()
      vim.cmd("silent! only")
    end)

    it("is not typed once its window shows another buffer", function()
      wait_while(function()
        vim.api.nvim_win_set_buf(home, vim.api.nvim_create_buf(true, false))
      end)
      dropped()
    end)

    it("is not typed once its window is closed", function()
      wait_while(function()
        vim.api.nvim_win_close(home, true)
      end)
      dropped()
    end)

    it("is typed while the cursor is in another window", function()
      wait_while(function()
        vim.cmd("new")
      end)
      delivered()
    end)

    it("is typed when it came from a float that is closed by now", function()
      local buf = vim.api.nvim_create_buf(false, true)
      local float = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        row = 1,
        col = 1,
        width = 20,
        height = 1,
      })
      wait_while(function()
        vim.api.nvim_win_close(float, true)
      end)
      delivered()
    end)
  end)

  it(
    "tmux: what can be refused is refused at once, the delivery gets the configured limit",
    function()
      local registry = require("terminal.core.registry").new()
      local tmux = require("terminal.backends.tmux").new(registry, nil, "%0")
      local start, err = tmux.prepare_send({ pane = "%1" }, "a\0b")
      assert.is_nil(start)
      assert.truthy(err:find("NUL", 1, true))
      start = tmux.prepare_send({ pane = "%1" }, "ls")
      assert.equals(0, #spawned, "preparing starts nothing")
      local result
      start(function(ok)
        result = ok
      end)
      assert.equals(1, #spawned)
      assert.is_true(vim.tbl_contains(spawned[1].argv, "send-keys"))
      assert.is_number(spawned[1].opts.timeout)
      answer(1)
      assert.is_true(result)
    end
  )
end)
