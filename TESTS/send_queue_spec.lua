---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/send_queue_spec.lua -- `send` to a multiplexer pane does not wait, and keeps the order.
--
-- No process is started: `exec.run` (the blocking runner) is the fake `wezterm cli`, `exec.spawn`
-- (the runner that does not block) keeps every callback of a delivery until the spec answers it. The
-- question whether a pane is there (`list`) is answered on the next turn of the main loop from the
-- fake, or held back too (`hold`). What is counted is calls and their order, not time.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local exec = require("terminal.core.exec")
local fake = dofile(
  (debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/fakes.lua"
).wezterm

describe("terminal: send to a pane", function()
  local terminal, state, spawned, warnings, posted
  local runner, probes, blocking
  local hold, split_fails ---@type boolean, boolean
  local saved = {}
  local group = vim.api.nvim_create_augroup("TerminalSendQueueSpec", { clear = true })

  local function sent_blocking()
    return #vim.tbl_filter(function(c)
      return c.argv[1] == "send-text"
    end, state.calls)
  end

  --- Let what is scheduled run: a few turns of the main loop, one answer can schedule the next.
  local function settle()
    for _ = 1, 3 do
      local drained = false
      vim.schedule(function()
        drained = true
      end)
      vim.wait(1000, function()
        return drained
      end)
    end
  end

  --- Answer delivery `i` and let what it schedules (the notification) run.
  local function answer(i, code)
    spawned[i].on_done({ code = code or 0, stdout = "", stderr = code and "timed out" or "" })
    settle()
  end

  --- Answer held question `i` with `res` (default: what the fake knows by now).
  local function answer_probe(i, res)
    probes[i].on_done(res or runner(probes[i].argv, probes[i].opts))
    settle()
  end

  --- How often the editor waited for a new pane.
  local function splits()
    return #vim.tbl_filter(function(sub)
      return sub == "split-pane"
    end, blocking)
  end

  before_each(function()
    saved.run, saved.spawn = exec.run, exec.spawn
    saved.notify, saved.executable = vim.notify, vim.fn.executable
    saved.pane = vim.env.WEZTERM_PANE
    vim.env.WEZTERM_PANE = "7"
    runner, state = fake()
    spawned, warnings, posted = {}, {}, {}
    probes, blocking = {}, {}
    hold, split_fails = false, false
    ---@diagnostic disable-next-line: duplicate-set-field
    exec.run = function(argv, opts)
      blocking[#blocking + 1] = argv[3]
      if split_fails and argv[3] == "split-pane" then
        return { code = 1, stdout = "", stderr = "no space for a pane" }
      end
      return runner(argv, opts)
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    exec.spawn = function(argv, opts, on_done)
      local call = { argv = argv, opts = opts, on_done = on_done }
      if argv[3] ~= "list" then
        spawned[#spawned + 1] = call
        return
      end
      probes[#probes + 1] = call
      if not hold then
        vim.schedule(function()
          on_done(runner(argv, opts))
        end)
      end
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
    -- a queue and a registry of its own: nothing a case left behind holds up or names another
    for _, mod in ipairs({
      "terminal",
      "terminal.config",
      "terminal.bindings",
      "terminal.status",
      "terminal.core.send_queue",
    }) do
      package.loaded[mod] = nil
    end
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

  --- The pane delivery `i` types into.
  local function pane_of(i)
    return spawned[i].argv[5]
  end

  --- A terminal `one` whose pane is known, with nothing waiting; from here on every question for a
  --- pane is held back and `blocking` starts again.
  ---@return string pane
  local function known_pane()
    assert.is_true((terminal.send("a", { name = "one", newline = true })))
    answer(1)
    hold, blocking = true, {}
    return pane_of(1)
  end

  local function send_one(text)
    return (terminal.send(text, { name = "one", newline = true }))
  end

  it("waits for no process when the pane is known, however long the question takes", function()
    known_pane()
    assert.is_true(send_one("b"))
    assert.is_true(send_one("c"))
    assert.same({}, blocking)
    assert.equals(1, #probes, "one question at a time")
    assert.is_number(probes[1].opts.timeout)
    assert.equals(1, #spawned, "nothing is typed before the answer")
  end)

  it("opens a pane that is gone again and types every waiting text into it, in order", function()
    local old = known_pane()
    state.panes[old] = nil
    assert.is_true(send_one("b"))
    assert.is_true(send_one("c"))
    assert.equals(0, splits(), "nothing is opened before the answer")

    answer_probe(1)
    assert.equals(1, splits())
    assert.equals(2, #spawned)
    assert.equals("b", text_of(2))
    local new = pane_of(2)
    assert.not_equals(old, new)

    answer(2)
    answer_probe(2)
    assert.equals(3, #spawned)
    assert.equals("c", text_of(3))
    assert.equals(new, pane_of(3))
    answer(3)

    assert.equals(1, splits(), "opened once")
    assert.same({ "a", "b", "c" }, posted)
    assert.same({}, warnings)
  end)

  it("types no waiting text into a new shell when the pane of a direct program is gone", function()
    assert.is_true((terminal.run({ "prog" }, { direct = true, name = "one", focus = false })))
    assert.is_true((terminal.send("a", { name = "one", newline = true })))
    settle()
    answer(1)
    hold, blocking = true, {}
    state.panes[pane_of(1)] = nil
    assert.is_true((terminal.send("rm", { name = "one" })))
    assert.is_true(send_one("y"))
    answer_probe(#probes)
    assert.equals(0, splits(), "no shell is opened for them")
    assert.equals(1, #spawned, "nothing more is typed")
    assert.equals(2, #warnings, vim.inspect(warnings))
    assert.truthy(warnings[1]:find("has ended", 1, true), warnings[1])
  end)

  it("types nothing and opens nothing for a terminal closed while it was asked about", function()
    known_pane()
    assert.is_true(send_one("b"))
    assert.equals(1, #probes)
    assert.is_true((terminal.close({ name = "one" })))
    answer_probe(1) -- the pane is gone by now, which must not open another
    assert.equals(1, #spawned)
    assert.equals(0, splits())
    assert.equals(1, #warnings)
    assert.truthy(warnings[1]:find("closed", 1, true), warnings[1])
  end)

  it("types into the pane all the same when the multiplexer cannot say", function()
    local pane = known_pane()
    assert.is_true(send_one("b"))
    assert.equals(1, #spawned, "the question comes first")
    answer_probe(1, { code = 124, stdout = "", stderr = "timed out" })
    assert.equals(2, #spawned)
    assert.equals(pane, pane_of(2))
    assert.equals(0, splits())
    assert.same({}, warnings)
  end)

  it("follows into the pane an `open` started while the old one was asked about", function()
    local old = known_pane()
    assert.is_true(send_one("b"))
    state.panes[old] = nil
    assert.is_not_nil((terminal.open({ name = "one", focus = false })))
    assert.equals(1, splits())

    answer_probe(1) -- an answer about the old pane
    answer_probe(2)
    assert.equals(1, splits(), "not opened a second time")
    assert.equals(2, #spawned)
    assert.equals("b", text_of(2))
    assert.not_equals(old, pane_of(2))
    assert.same({}, warnings)
  end)

  it("opens the pane again when `list` has dropped it while the text waited", function()
    local old = known_pane()
    assert.is_true(send_one("b"))
    state.panes[old] = nil
    assert.same({}, terminal.list(true))

    answer_probe(1)
    assert.equals(1, splits())
    assert.equals(2, #spawned)
    assert.equals("b", text_of(2))
    assert.not_equals(old, pane_of(2))
    assert.same({}, warnings)
  end)

  it("says so for every waiting text when no new pane can be started, and tries once", function()
    local old = known_pane()
    state.panes[old] = nil
    split_fails = true
    assert.is_true(send_one("b"))
    assert.is_true(send_one("c"))
    answer_probe(1)

    assert.equals(1, splits())
    assert.equals(1, #spawned, "nothing is typed anywhere")
    local unsent = vim.tbl_filter(function(msg)
      return msg:find("not sent", 1, true) ~= nil
    end, warnings)
    assert.equals(2, #unsent, vim.inspect(warnings))
  end)

  it("asks again for a text that had to wait, also the first one for its pane", function()
    assert.is_true(send_one("a"))
    assert.is_true((terminal.send("b", { name = "two" }))) -- opens the pane, then waits
    local old = tostring(state.next_id - 1)
    state.panes[old] = nil
    hold, blocking = true, {}

    answer(1)
    assert.equals(1, #spawned)
    answer_probe(1)
    assert.equals(1, splits())
    assert.equals("b", text_of(2))
    assert.not_equals(old, pane_of(2))
  end)

  it("still asks before it returns for a `send` with focus = true", function()
    known_pane()
    assert.is_true((terminal.send("b", { name = "one", focus = true })))
    assert.is_true(vim.tbl_contains(blocking, "list"))
    assert.equals(0, #probes)
    assert.equals(2, #spawned)
  end)

  it("tmux: the question says there, gone, or nothing when tmux cannot be asked", function()
    local registry = require("terminal.core.registry").new()
    local tmux = require("terminal.backends.tmux").new(registry, nil, "%0")
    local answers = {}
    for i, res in ipairs({
      { code = 0, stdout = "%0 1 1\n%1 0 1\n", stderr = "" },
      { code = 0, stdout = "%0 1 1\n", stderr = "" },
      { code = 124, stdout = "", stderr = "timed out" },
    }) do
      ---@diagnostic disable-next-line: missing-fields
      tmux.probe_async({ pane = "%1" }, function(there, err)
        answers[i] = { there = there, err = err }
      end)
      assert.is_nil(answers[i], "answered before the process could have ended")
      assert.is_number(spawned[i].opts.timeout)
      spawned[i].on_done(res)
    end
    assert.is_true(answers[1].there)
    assert.is_false(answers[2].there)
    assert.is_nil(answers[3].there)
    assert.truthy(answers[3].err:find("timed out", 1, true), answers[3].err)
  end)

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

  it("delivers what waits after another buffer was opened in the same window", function()
    local win, before = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    terminal.send("one", { newline = true })
    terminal.send("two", { newline = true })
    assert.equals(1, #spawned)
    local other = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_win_set_buf(win, other)
    answer(1)
    assert.equals(2, #spawned, "the second text is not lost")
    answer(2)
    vim.api.nvim_win_set_buf(win, before)
    vim.api.nvim_buf_delete(other, { force = true })

    assert.equals("one", text_of(1))
    assert.equals("two", text_of(2))
    assert.same({ "one", "two" }, posted)
    assert.same({}, warnings)
  end)

  it(
    "tmux: what can be refused is refused at once, the delivery gets the configured limit",
    function()
      local registry = require("terminal.core.registry").new()
      local tmux = require("terminal.backends.tmux").new(registry, nil, "%0")
      ---@diagnostic disable-next-line: missing-fields
      local handle = { pane = "%1" } --[[@as Terminal.Handle]]
      local start, err = tmux.prepare_send(handle, "a\0b")
      assert.is_nil(start)
      assert.truthy(err:find("NUL", 1, true))
      start = tmux.prepare_send(handle, "ls")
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
