---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/switch_spec.lua -- several terminals in one window: switching, new, next / prev, and what
-- appears when the one on the screen is closed.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")
local fakes = dofile(here .. "/support/fakes.lua")

local api = vim.api

describe("several terminals in one window", function()
  local terminal, notices
  local all_notices = {} -- (lib.nvim reports a wrong key name once in the life of the editor)
  local original_notify = vim.notify

  ---@param opts? table
  local function setup(opts)
    terminal.setup(vim.tbl_deep_extend("force", {
      shell = jobs.sleeper(),
      start_insert = false,
      commands = false,
    }, opts or {}))
  end

  before_each(function()
    for name in pairs(package.loaded) do
      if name == "terminal" or name:find("^terminal%.") then
        package.loaded[name] = nil
      end
    end
    notices = {}
    -- Test double: capture what would be shown to the user; restored in after_each.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      notices[#notices + 1] = msg
      all_notices[#all_notices + 1] = msg
    end
    terminal = require("terminal")
    setup()
  end)

  after_each(function()
    for _, win in ipairs(api.nvim_list_wins()) do
      vim.wo[win].winfixbuf = false
    end
    jobs.settle()
    terminal.teardown()
    vim.cmd("silent! tabonly")
    vim.cmd("silent! only")
    -- Restore the original.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = original_notify
  end)

  ---@param word string
  ---@return boolean
  local function said(word)
    vim.wait(200, function()
      return #notices > 0
    end)
    return table.concat(notices, "\n"):find(word, 1, true) ~= nil
  end

  --- The names of the terminals on the screen, in the order of their windows.
  ---@return string
  local function shown()
    local out = {}
    for _, win in ipairs(api.nvim_list_wins()) do
      for _, h in ipairs(terminal.list(true)) do
        if h.bufnr == api.nvim_win_get_buf(win) then
          out[#out + 1] = h.name
        end
      end
    end
    return table.concat(out, ",")
  end

  ---@param h Terminal.Handle
  ---@return integer win Of a terminal that is on the screen (of another one nil, which fails the assertion on it)
  local function win_of(h)
    return vim.fn.win_findbuf(h.bufnr)[1]
  end

  ---@param win integer
  ---@return string
  local function title(win)
    return vim.inspect(api.nvim_win_get_config(win).title)
  end

  --- A command that ran to its end and stays, in no window.
  ---@param name string
  ---@return Terminal.Handle
  local function finished(name)
    local _, _, h =
      terminal.run(jobs.exit_with(3), { direct = true, name = name, layout = "split" })
    assert.is_true(jobs.wait(function()
      return h.exited == true
    end))
    terminal.toggle() -- (the cursor is in it: hidden)
    assert.equals(0, #vim.fn.win_findbuf(h.bufnr))
    return h
  end

  describe("a number above 9999, which the clicks in the bar have for themselves", function()
    local REASON = "count must be a number from 1 to 9999"

    it("is refused as a count by every call, and starts nothing", function()
      for _, count in ipairs({ 10000, 10001, 10002, 12345 }) do
        local at = { count = count }
        local calls = {
          open = { terminal.open(at) },
          toggle = { terminal.toggle(at) },
          new = { terminal.new(at) },
          hide = { terminal.hide(at) },
          close = { terminal.close(at) },
          switch = { terminal.switch(count) },
          rename = { terminal.rename(at, "x") },
          pin = { terminal.pin(at) },
          adopt = { terminal.adopt(at) },
          output = { terminal.output(at) },
          send = { terminal.send("x", { count = count }) },
          run = { terminal.run("x", { count = count }) },
          direct = { terminal.run(jobs.sleeper(), { count = count, direct = true }) },
        }
        for name, answer in pairs(calls) do
          assert.falsy(answer[1], name)
          assert.truthy(
            tostring(answer[2]):find(REASON, 1, true),
            name .. ": " .. vim.inspect(answer)
          )
        end
      end
      assert.equals(0, #terminal.list(true))
      assert.is_true(said(REASON))
    end)

    it("is refused before the toggle key, too", function()
      api.nvim_feedkeys(vim.keycode("12345<A-h>"), "x", false)
      assert.is_true(said(REASON))
      assert.equals(0, #terminal.list(true))
    end)

    it("9999 is a terminal like any other", function()
      assert.equals(9999, terminal.open({ count = 9999 }).number)
      jobs.settle()
    end)

    it("is a name on the command line, and asked for as `number` the smallest free one", function()
      setup({ commands = true })
      vim.cmd("Terminal open 10001")
      local named = terminal.list()[1]
      assert.equals("10001", named.name)
      assert.equals(2, named.number)
      assert.equals(3, terminal.open({ name = "other", number = 10002 }).number)
      jobs.settle()
    end)
  end)

  describe("switching", function()
    it("puts the other terminal into the same float and keeps the window as it is", function()
      local main = terminal.open()
      local win = win_of(main)
      local wins = #api.nvim_list_wins()
      vim.wo[win].winblend = 20
      api.nvim_win_set_config(win, { relative = "editor", row = 1, col = 2 })
      terminal.toggle({ count = 2 })
      local two = terminal.list()[2]
      assert.equals(win, win_of(two))
      assert.equals(wins, #api.nvim_list_wins())
      assert.equals(0, #vim.fn.win_findbuf(main.bufnr))
      assert.equals(-1, vim.fn.jobwait({ main.job }, 0)[1], "main keeps running")
      assert.equals(20, vim.wo[win].winblend)
      assert.is_false(vim.wo[win].number)
      local config = api.nvim_win_get_config(win)
      assert.same({ 1, 2 }, { config.row, config.col }, "a float the user moved stays there")
      assert.truthy(title(win):find("2", 1, true), title(win))
      vim.wo[win].winblend = 30
      terminal.toggle({ count = 1 })
      assert.equals(win, win_of(main))
      assert.equals(30, vim.wo[win].winblend, "it belongs to the window, not to the terminal")
      assert.truthy(title(win):find("main", 1, true), title(win))
    end)

    it("sets the window options again, whatever the windows of before had", function()
      terminal.open({ layout = "split" })
      terminal.new()
      vim.wo[0].number = true
      terminal.switch(1)
      assert.is_false(vim.wo[0].number)
      terminal.switch(2)
      assert.is_false(vim.wo[0].number)
    end)

    it("takes over the layout of the window", function()
      terminal.open({ layout = "vsplit" })
      assert.equals("vsplit", terminal.open({ name = "b" }).layout)
      jobs.settle()
      terminal.hide({ name = "b" })
      terminal.open({ layout = "float" })
      terminal.open({ name = "b" })
      assert.equals("float", terminal.list()[2].layout)
      vim.cmd("wincmd J")
      assert.equals("", api.nvim_win_get_config(0).relative)
      assert.equals("split", terminal.open().layout, "a float that became a split")
    end)

    it("gives a run with its own title and size its frame, and the next one theirs", function()
      local main = terminal.open()
      local win = win_of(main)
      local width = api.nvim_win_get_width(win)
      local _, _, job = terminal.run(jobs.sleeper(), {
        direct = true,
        name = "job",
        title = "Git",
        float = { width = 0.5, winblend = 10 },
      })
      assert.not_equals(win, win_of(job), "run opens its own window, as it always did")
      jobs.settle()
      terminal.hide({ name = "job" })
      terminal.open()
      terminal.open({ name = "job" })
      assert.equals(win, win_of(job))
      assert.is_true(api.nvim_win_get_width(win) < width)
      assert.equals(10, vim.wo[win].winblend)
      assert.truthy(title(win):find("Git", 1, true), title(win))
      terminal.open()
      assert.equals(width, api.nvim_win_get_width(win))
      assert.equals(0, vim.wo[win].winblend)
    end)

    it("a layout that is named gets a window of its own", function()
      local main = terminal.open()
      terminal.open({ name = "b", layout = "vsplit" })
      assert.equals(1, #vim.fn.win_findbuf(main.bufnr))
      assert.equals(2, #vim.split(shown(), ","))
    end)

    it("without the focus nothing is switched", function()
      local main = terminal.open({ layout = "split" })
      terminal.open({ name = "b", focus = false })
      assert.equals(main.bufnr, api.nvim_get_current_buf())
      assert.equals(2, #vim.split(shown(), ","))
    end)

    it("never crosses the project: that terminal gets its own window", function()
      local base = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(base .. "/other/.git", "p")
      local main = terminal.open({ layout = "split" })
      local other = terminal.open({ dir = base .. "/other" })
      assert.not_equals(main.root, other.root)
      assert.equals(1, #vim.fn.win_findbuf(main.bufnr))
      terminal.next()
      assert.equals(other.bufnr, api.nvim_get_current_buf(), "the only one of its project")
    end)

    it("one that is on the screen already gets the focus, no second window", function()
      local main = terminal.open({ layout = "split" })
      local b = terminal.open({ name = "b", layout = "vsplit" })
      assert.is_true((terminal.switch(1)))
      assert.equals(main.bufnr, api.nvim_get_current_buf())
      assert.equals(1, #vim.fn.win_findbuf(b.bufnr))
    end)

    it("of several windows of a terminal the one in this tab page is meant", function()
      local main = terminal.open({ layout = "split" })
      vim.cmd("tabnew")
      vim.cmd("sbuffer " .. main.bufnr)
      local second = api.nvim_get_current_win()
      vim.cmd("wincmd p")
      terminal.open()
      assert.equals(second, api.nvim_get_current_win())
      -- only this window changes, the other one still shows it
      terminal.toggle({ count = 2 })
      assert.equals(1, #vim.fn.win_findbuf(main.bufnr))
    end)

    it("a command that cannot start leaves the terminal that was there", function()
      local main = terminal.open()
      local win = win_of(main)
      terminal.setup({ shell = { "definitely-not-a-program-xyz" }, commands = false })
      assert.is_nil((terminal.new()))
      assert.equals(win, win_of(main))
      assert.equals(1, #terminal.list())
      assert.truthy(title(win):find("main", 1, true), title(win))
    end)

    it("'winfixbuf' is an answer, and the new terminal leaves nothing behind", function()
      local main = terminal.open()
      vim.wo[0].winfixbuf = true
      local bufs = #api.nvim_list_bufs()
      local ok, h, err = pcall(terminal.new)
      assert.is_true(ok, tostring(h))
      assert.is_nil(h)
      assert.truthy(err:find("E1513", 1, true), err)
      assert.equals(main.bufnr, api.nvim_get_current_buf())
      assert.is_true(jobs.wait(function()
        return #api.nvim_list_bufs() == bufs
      end))
      assert.equals(1, #terminal.list())
    end)

    it("a text lock is an answer, not an error", function()
      terminal.open()
      terminal.open({ name = "b" })
      local result
      vim.keymap.set("n", "<Plug>(switch-spec)", function()
        result = { pcall(terminal.next) }
        return ""
      end, { expr = true })
      api.nvim_feedkeys(vim.keycode("<Plug>(switch-spec)"), "x", false)
      vim.keymap.del("n", "<Plug>(switch-spec)")
      assert.same({ true, false }, { result[1], result[2] })
      assert.truthy(result[3]:find("E565", 1, true), result[3])
      assert.equals("b", shown())
    end)

    it("the command-line window is an answer, not an error", function()
      local main = terminal.open({ layout = "split" })
      terminal.hide()
      local visible = terminal.open({ name = "b", layout = "split" })
      vim.cmd("wincmd p")
      local result = {}
      api.nvim_create_autocmd("CmdwinEnter", {
        once = true,
        callback = function()
          result.hidden = { pcall(terminal.switch, 1) }
          result.new = { pcall(terminal.new) }
          result.visible = { pcall(terminal.switch, visible.number) }
        end,
      })
      pcall(function()
        vim.cmd("normal! q:")
      end)
      if not result.hidden then
        print("n/a  this editor has no command-line window without a UI")
        assert.is_not_nil(main)
        return
      end
      if vim.fn.has("nvim-0.13") == 1 then
        -- a window like any other there (|news-0.13|): nothing is refused
        if vim.fn.getcmdwintype() ~= "" then
          vim.cmd("quit")
        end
        assert.same({ true, true }, { result.hidden[1], result.hidden[2] })
        assert.is_true(result.new[1])
        assert.is_table(result.new[2])
        assert.same({ true, true }, { result.visible[1], result.visible[2] })
        return
      end
      assert.same({ true, false }, { result.hidden[1], result.hidden[2] })
      assert.truthy(tostring(result.hidden[3]):find("E11", 1, true), vim.inspect(result.hidden))
      assert.is_true(result.new[1])
      assert.is_nil(result.new[2])
      assert.same({ true, false }, { result.visible[1], result.visible[2] })
    end)
  end)

  describe("new, next, prev and switch", function()
    it("new starts one with the smallest free number, in the window of the cursor's one", function()
      local main = terminal.open()
      local win = win_of(main)
      local two = terminal.new()
      assert.same({ 2, "2" }, { two.number, two.name })
      assert.equals(win, win_of(two))
      assert.equals("2", shown())
      local three = terminal.new({ layout = "split" })
      assert.same({ 3, "split" }, { three.number, three.layout })
      jobs.settle()
      terminal.close({ name = "2" })
      assert.equals(2, terminal.new({ focus = false }).number)
    end)

    it("new outside of a terminal opens a window, and takes a name and a folder", function()
      local base = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(base .. "/.git", "p")
      vim.fn.mkdir(base .. "/docs", "p")
      local h = terminal.new({ name = "docs", dir = base .. "/docs", focus = false })
      assert.same({ "docs", 2 }, { h.name, h.number })
      assert.equals(base .. "/docs", vim.fs.normalize(h.cwd))
      local again, err = terminal.new({ name = "docs", dir = base .. "/docs" })
      assert.is_nil(again)
      assert.truthy(err:find("already", 1, true), err)
      assert.is_true(said("already"))
      assert.is_nil((terminal.new({ layout = "nowhere" })))
    end)

    it("next and prev go round in the order of the numbers", function()
      terminal.open()
      terminal.new()
      terminal.open({ name = "api" })
      local seen = {}
      for _ = 1, 3 do
        assert.is_true((terminal.next()))
        seen[#seen + 1] = shown()
      end
      assert.same({ "main", "2", "api" }, seen)
      terminal.prev()
      assert.equals("2", shown())
      terminal.prev()
      terminal.prev()
      assert.equals("api", shown())
    end)

    it("next leaves the panes of a multiplexer out", function()
      local wezterm = require("terminal.backends.wezterm")
      local runner = fakes.wezterm()
      local saved = { wezterm.default_runner, wezterm.available }
      wezterm.default_runner = runner
      -- Test double: a wezterm that is there; the original is restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      wezterm.available = function()
        return true, nil
      end
      terminal.open()
      terminal.open({ name = "b" })
      terminal.open({ name = "c" })
      jobs.settle()
      local ok, err = terminal.pin({ name = "b" }, { backend = "wezterm" })
      terminal.open()
      terminal.next()
      local after = shown()
      -- Restore the originals.
      wezterm.default_runner, wezterm.available = saved[1], saved[2]
      assert.is_true(ok, err)
      assert.equals("c", after)
      terminal.close({ name = "b" })
    end)

    it(
      "next outside brings the terminal in use back, and starts main when there is none",
      function()
        terminal.next()
        assert.equals("main", shown())
        terminal.new()
        jobs.settle()
        terminal.toggle()
        terminal.next()
        assert.equals("2", shown())
      end
    )

    it("next and prev outside take a running terminal that never had the focus", function()
      for _, go in ipairs({ terminal.next, terminal.prev }) do
        terminal.open({ name = "b", focus = false, layout = "split" })
        jobs.settle()
        terminal.hide({ name = "b" })
        assert.is_true((go()))
        assert.equals("b", shown())
        assert.equals(1, #terminal.list(), "no main beside it")
        jobs.settle()
        terminal.close({ name = "b" })
      end
    end)

    it("a terminal whose job has ended is gone to as it is", function()
      local job = finished("job")
      terminal.open()
      terminal.next()
      assert.equals(job.bufnr, api.nvim_get_current_buf())
      terminal.switch(1)
      terminal.switch(job.number)
      assert.equals(job.bufnr, api.nvim_get_current_buf())
    end)

    it("terminal mode goes on, starts when it is off, and ends at an ended terminal", function()
      local job = finished("job")
      setup({ start_insert = true })
      terminal.open()
      local commands, mode = {}, "t"
      local original = { vim.cmd, api.nvim_get_mode }
      -- Test doubles: the mode a spec cannot be in, and what is done about it; restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.cmd = function(command, ...)
        -- (the ended terminal says so as well when it is entered: twice in a row is once)
        if commands[#commands] ~= command then
          commands[#commands + 1] = command
        end
        return original[1](command, ...)
      end
      ---@diagnostic disable-next-line: duplicate-set-field
      api.nvim_get_mode = function()
        return { mode = mode, blocking = false }
      end
      local ok, err = pcall(function()
        terminal.new()
        assert.same({}, commands, "it is on already")
        terminal.switch(job.number)
        assert.same({ "stopinsert" }, commands)
        mode = "nt"
        terminal.switch(1)
        assert.same({ "stopinsert", "startinsert" }, commands)
      end)
      -- Restore the originals.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.cmd, api.nvim_get_mode = original[1], original[2]
      vim.cmd("stopinsert")
      assert(ok, err)
    end)

    it("switch neither hides nor starts one", function()
      terminal.open()
      assert.is_true((terminal.switch(1)))
      assert.equals("main", shown())
      local ok, err = terminal.switch(7)
      assert.is_false(ok)
      assert.truthy(err:find("no terminal 7", 1, true), err)
      assert.is_true(said("no terminal 7"))
      assert.equals(1, #terminal.list())
      assert.is_false((terminal.switch("x")))
    end)
  end)

  describe("closing the terminal on the screen", function()
    it(
      "shows the one that was used before it in the same window, then closes with the last",
      function()
        local win = win_of(terminal.open())
        terminal.open({ name = "b" })
        terminal.open({ name = "c" })
        terminal.open({ name = "b" })
        local c = terminal.list()[3]
        jobs.settle()
        assert.is_true((terminal.close({ name = "b" })))
        assert.equals(win, win_of(c))
        assert.equals("c", shown())
        jobs.settle()
        terminal.close({ name = "c" })
        assert.equals("main", shown())
        assert.is_true(api.nvim_win_is_valid(win))
        jobs.settle()
        terminal.close()
        assert.is_false(api.nvim_win_is_valid(win))
      end
    )

    it("the window changes only after the job has ended", function()
      local main = terminal.open()
      local b = terminal.open({ name = "b" })
      local running
      api.nvim_create_autocmd("BufEnter", {
        buffer = main.bufnr,
        once = true,
        callback = function()
          running = not b.exited
        end,
      })
      jobs.settle()
      terminal.close({ name = "b" })
      assert.is_false(running)
    end)

    it(
      "a shell that ends does the same, also without the focus, which stays where it is",
      function()
        local main = terminal.open({ layout = "split" })
        local b = terminal.open({ name = "b" })
        local win = win_of(b)
        vim.cmd("wincmd p")
        local editing = api.nvim_get_current_win()
        jobs.settle()
        jobs.stop(b)
        assert.is_true(jobs.wait(function()
          return #terminal.list() == 1
        end))
        assert.equals("main", shown())
        assert.equals(win, win_of(terminal.list()[1]))
        assert.equals(editing, api.nvim_get_current_win())
        assert.is_true(main.used < b.used, "it was shown, not used")
      end
    )

    it("a hidden one shows nothing", function()
      terminal.open()
      terminal.open({ name = "b" })
      jobs.settle()
      terminal.toggle()
      terminal.close({ name = "b" })
      assert.equals("", shown())
    end)

    it("of another project nothing comes back", function()
      local base = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(base .. "/.git", "p")
      terminal.open()
      jobs.settle()
      terminal.toggle()
      local other = terminal.open({ dir = base })
      jobs.settle()
      terminal.close({ dir = base, name = other.name })
      assert.equals("", shown())
    end)

    it("one that is on the screen already is not shown a second time", function()
      local main = terminal.open({ layout = "split" })
      terminal.open({ name = "b", layout = "vsplit" })
      jobs.settle()
      terminal.close({ name = "b" })
      assert.equals(1, #vim.fn.win_findbuf(main.bufnr))
      assert.equals("main", shown())
    end)

    it("shown in two windows: one shows the other terminal, the second closes", function()
      terminal.open({ layout = "split" })
      local b = terminal.open({ name = "b" })
      vim.cmd("belowright split")
      assert.equals(2, #vim.fn.win_findbuf(b.bufnr))
      local cursor = api.nvim_get_current_win()
      jobs.settle()
      terminal.close({ name = "b" })
      assert.equals("main", shown())
      assert.equals(cursor, api.nvim_get_current_win(), "the one the cursor is in stays")
    end)

    it("a window with 'winfixbuf' closes instead", function()
      terminal.open({ layout = "split" })
      terminal.open({ name = "b" })
      vim.wo[0].winfixbuf = true
      jobs.settle()
      assert.is_true((terminal.close({ name = "b" })))
      assert.equals("", shown())
      assert.equals(1, #terminal.list())
    end)

    it("a command in a window of its own ends: the window closes, nothing comes back", function()
      terminal.open()
      jobs.settle()
      terminal.toggle()
      local before = api.nvim_get_current_win()
      local _, _, job =
        terminal.run(jobs.sleeper(), { direct = true, name = "lg", close = "always" })
      jobs.settle()
      jobs.stop(job)
      assert.is_true(jobs.wait(function()
        return #terminal.list() == 1
      end))
      assert.equals("", shown())
      assert.equals(before, api.nvim_get_current_win())
    end)

    it("a command that was switched to ends: the terminal before it comes back", function()
      local _, _, job = terminal.run(
        jobs.sleeper(),
        { direct = true, name = "lg", close = "always", focus = false, layout = "split" }
      )
      jobs.settle()
      terminal.hide({ name = "lg" })
      terminal.open()
      terminal.open({ name = "lg" })
      jobs.settle()
      jobs.stop(job)
      assert.is_true(jobs.wait(function()
        return #terminal.list() == 1
      end))
      assert.equals("main", shown())
    end)

    it(
      "a run that replaces a terminal, a new shell for an ended one and teardown bring nothing back",
      function()
        terminal.open({ name = "old" })
        jobs.settle()
        terminal.toggle()
        terminal.run(jobs.sleeper(), { direct = true, name = "job", layout = "split" })
        jobs.settle()
        terminal.run(jobs.sleeper(), { direct = true, name = "job", layout = "split" })
        assert.equals("job", shown())
        jobs.settle()
        terminal.close({ name = "job" })
        terminal.hide({ name = "old" })
        assert.equals("", shown())

        local _, _, ended =
          terminal.run(jobs.exit_with(0), { direct = true, name = "ended", layout = "split" })
        assert.is_true(jobs.wait(function()
          return ended.exited == true
        end))
        terminal.open({ name = "ended" })
        assert.equals("ended", shown())
        jobs.settle()
        terminal.teardown()
        assert.equals(0, #terminal.list())
      end
    )

    it("a pin brings nothing back", function()
      local wezterm = require("terminal.backends.wezterm")
      local saved = { wezterm.default_runner, wezterm.available }
      wezterm.default_runner = fakes.wezterm()
      -- Test double: a wezterm that is there; the original is restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      wezterm.available = function()
        return true, nil
      end
      terminal.open()
      terminal.open({ name = "b" })
      jobs.settle()
      local ok, err = terminal.pin({ name = "b" }, { backend = "wezterm" })
      local after = shown()
      terminal.close({ name = "b" })
      -- Restore the originals.
      wezterm.default_runner, wezterm.available = saved[1], saved[2]
      assert.is_true(ok, err)
      assert.equals("", after)
    end)
  end)

  describe("keys", function()
    ---@param bufnr integer
    ---@param mode string
    ---@return string "+,1,2,...,n,p": what follows Alt, of the keys this plugin set
    local function alt_keys(bufnr, mode)
      local out = {}
      for _, map in ipairs(api.nvim_buf_get_keymap(bufnr, mode)) do
        -- (the plain keys, `+` and the like: tab_keys_spec)
        local key = map.lhs:match("^<M%-(.+)>$") or map.lhs:match("^<F%d>$")
        if key and vim.startswith(map.desc or "", "terminal: ") then
          out[#out + 1] = key
        end
      end
      table.sort(out)
      return table.concat(out, ",")
    end

    it("are set in the terminals of this plugin and nowhere else", function()
      local h = terminal.open({ layout = "split" })
      for _, mode in ipairs({ "n", "t" }) do
        assert.equals("+,1,2,3,4,5,6,7,8,9,?,n,p", alt_keys(h.bufnr, mode))
        -- (`new` is there in Normal mode everywhere: bindings_spec)
        local only_here = mode == "n" and { "<M-n>", "<M-p>", "<M-1>" }
          or { "<M-+>", "<M-n>", "<M-p>", "<M-1>" }
        for _, lhs in ipairs(only_here) do
          for _, map in ipairs(api.nvim_get_keymap(mode)) do
            assert.not_equals(lhs, map.lhs)
          end
        end
      end
      vim.cmd("new")
      vim.fn.jobstart(jobs.sleeper(), { term = true })
      assert.equals("", alt_keys(0, "t"), "a terminal of somebody else")
      vim.fn.jobstop(vim.b.terminal_job_id)
      vim.cmd("bwipeout!")
    end)

    it("do what they say", function()
      local main = terminal.open()
      ---@param lhs string
      local function press(lhs)
        vim.fn.maparg(lhs, "t", false, true).callback()
      end
      press("<A-+>")
      press("<A-+>")
      assert.equals("3", shown())
      press("<A-n>")
      assert.equals("main", shown())
      press("<A-p>")
      assert.equals("3", shown())
      press("<A-2>")
      assert.equals("2", shown())
      assert.equals(main, terminal.list()[1])
    end)

    it(
      "a second setup moves them, one with false gives a key back, and nothing is doubled",
      function()
        local h = terminal.open({ layout = "split" })
        setup({ keymaps = { new = "<A-c>", next = false, ["goto"] = { "<A-%d>", "<F%d>" } } })
        assert.equals(
          "1,2,3,4,5,6,7,8,9,<F1>,<F2>,<F3>,<F4>,<F5>,<F6>,<F7>,<F8>,<F9>,?,c,p",
          alt_keys(h.bufnr, "n")
        )
        setup({ keymaps = { ["goto"] = false } })
        assert.equals("+,?,n,p", alt_keys(h.bufnr, "n"))
        vim.keymap.set("n", "<A-9>", "x", { buffer = h.bufnr, desc = "my own" })
        setup({ keymaps = { preset = false } })
        assert.equals("", alt_keys(h.bufnr, "n"))
        assert.equals("my own", vim.fn.maparg("<A-9>", "n", false, true).desc)
        ---@diagnostic disable-next-line: assign-type-mismatch
        setup({ keymaps = false })
        assert.equals("", alt_keys(h.bufnr, "n"))
        vim.wait(50)
        assert.equals(0, #notices, vim.inspect(notices))
        assert.is_nil(table.concat(all_notices, "\n"):find("no such keymap action: new", 1, true))
        assert.is_nil(table.concat(all_notices, "\n"):find("no such keymap action: [gnp]"))
      end
    )

    it("a goto without %d is reported and binds nothing, a wrong name is reported too", function()
      setup({ keymaps = { ["goto"] = "<A-g>", nexxt = "<A-x>" } })
      assert.is_true(said("keymaps.goto must be a pattern"))
      assert.truthy(table.concat(notices, "\n"):find("nexxt", 1, true))
      local h = terminal.open({ layout = "split" })
      assert.equals("+,?,n,p", alt_keys(h.bufnr, "t"))
    end)
  end)
end)
