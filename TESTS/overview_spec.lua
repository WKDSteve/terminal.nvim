---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/overview_spec.lua -- the window with the terminals of a project: what it says, its keys, and
-- which keys the actions between terminals leave to others.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")

local api = vim.api

describe("terminal.overview", function()
  local terminal, overview, notices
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
    end
    terminal = require("terminal")
    overview = require("terminal.overview")
    setup()
  end)

  after_each(function()
    overview.close()
    jobs.settle()
    terminal.teardown()
    for _, lhs in ipairs({ "<A-?>", "<A-c>", "<A-s>" }) do
      pcall(vim.keymap.del, { "n", "t" }, lhs)
      pcall(vim.keymap.del, "n", lhs)
    end
    pcall(api.nvim_del_user_command, "Terminal")
    vim.cmd("silent! tabonly")
    vim.cmd("silent! only")
    -- Restore the original.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = original_notify
  end)

  local function tick()
    vim.wait(30)
  end

  --- The lines of the overview, one blank between the words.
  ---@return string[]
  local function lines()
    assert(vim.bo.filetype == "terminal-overview", "the cursor is in the overview")
    return vim.tbl_map(function(line)
      return vim.trim((line:gsub("%s+", " ")))
    end, api.nvim_buf_get_lines(0, 0, -1, false))
  end

  ---@param lhs string
  local function press(lhs)
    local map = vim.fn.maparg(lhs, "n", false, true)
    assert(map.callback, "no map for " .. lhs)
    map.callback()
  end

  describe("while the list changes, the cursor", function()
    ---@return integer
    local function line()
      return api.nvim_win_get_cursor(0)[1]
    end

    --- The names of the terminals that are left.
    ---@return string
    local function names()
      local out = terminal.names()
      table.sort(out)
      return table.concat(out, " ")
    end

    before_each(function()
      terminal.open({ layout = "split" })
      for _, name in ipairs({ "b", "c", "d" }) do
        terminal.new({ name = name })
      end
      terminal.overview()
    end)

    it("starts on the first terminal when the overview is opened outside of them", function()
      overview.close()
      terminal.toggle()
      terminal.overview()
      assert.equals(1, line())
    end)

    it("stays on its terminal when one above it goes", function()
      api.nvim_win_set_cursor(0, { 3, 0 })
      terminal.close({ name = "main" })
      tick()
      assert.equals(2, line())
      press("x")
      assert.equals("b d", names())
    end)

    it("goes below the terminals when its own goes, and x closes none", function()
      api.nvim_win_set_cursor(0, { 2, 0 })
      terminal.close({ name = "b" })
      tick()
      assert.equals(4, line())
      assert.equals("", api.nvim_get_current_line())
      press("x")
      assert.equals("c d main", names())
    end)

    it("stays below the terminals when one is added", function()
      api.nvim_win_set_cursor(0, { 5, 0 })
      terminal.open({ name = "e", layout = "split", focus = false })
      tick()
      assert.equals(6, line())
      press("x")
      assert.equals("b c d e main", names())
    end)

    it("goes to the next terminal after an x, and from the last one to the one above", function()
      api.nvim_win_set_cursor(0, { 2, 0 })
      press("x")
      tick()
      assert.equals(2, line())
      press("x")
      tick()
      assert.equals(2, line())
      assert.equals("d main", names())
      press("x")
      tick()
      assert.equals(1, line())
      assert.equals("main", names())
    end)

    it("goes below the terminals after an x on one that had gone already", function()
      api.nvim_win_set_cursor(0, { 2, 0 })
      -- (not drawn again yet: that comes a moment later)
      require("terminal.bar").on_refresh = nil
      terminal.close({ name = "b" })
      press("x")
      press("x")
      assert.equals("c d main", names())
    end)
  end)

  it("lists number, name, state and the command or the directory, then the real keys", function()
    local main = terminal.open({ layout = "split" })
    local base = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(base, "p")
    local _, _, job = terminal.run(
      jobs.exit_with(3),
      { direct = true, name = "job", layout = "vsplit", focus = false }
    )
    assert.is_true(jobs.wait(function()
      return job.exited == true
    end))
    assert.is_true((terminal.overview()))
    local command = table.concat(jobs.exit_with(3), " ")
    assert.same({
      "[1] main running",
      "2 job ended (3) " .. command,
      "",
      "1-9 go to + new x close q quit",
      "Alt-h hide this one",
      "Alt-+ new one",
      "in a terminal only:",
      "Alt-n / Alt-p next / previous",
      "Alt-1 … Alt-9 go to that number",
      "Alt-? open or close this",
    }, lines())
    assert.equals(1, api.nvim_win_get_cursor(0)[1])
    local title = api.nvim_win_get_config(0).title[1]
    assert.equals((" Terminals · %s "):format(vim.fs.basename(main.root)), title[1])
    assert.equals("NormalFloat", title[2][1], "on the ground of the float")
    -- the state has the colour of its sign
    local marks = api.nvim_buf_get_extmarks(
      0,
      api.nvim_get_namespaces()["terminal.overview"],
      { 1, 0 },
      { 1, -1 },
      { details = true }
    )
    assert.equals("TerminalBarExited", marks[1][4].hl_group)
    assert.equals(
      "ended (3)",
      api.nvim_buf_get_text(0, 1, marks[1][3], 1, marks[1][4].end_col, {})[1]
    )
  end)

  it(
    "names a directory of its own, new output and a pane, and keeps columns under wide names",
    function()
      local handles = {
        { number = 1, name = "日本", root = "/p", cwd = "/p", backend = "native", bufnr = 1 },
        {
          number = 12,
          name = "docs/",
          root = "/p",
          cwd = "/p/docs",
          backend = "native",
          unseen = true,
        },
        { number = 3, name = "a\nb", root = "/p", cwd = "/p", backend = "tmux" },
      }
      local got, rows = overview.lines(handles, 1)
      assert.equals("  [1] 日本    running", got[1])
      assert.equals("  12  docs/   new output   /p/docs", got[2])
      assert.equals("   3  a b     tmux pane", got[3])
      assert.equals("TerminalBarOutput", rows[2].group)
      assert.is_truthy(overview.lines({}, nil)[1]:find("no terminal yet", 1, true))
    end
  )

  it("the keys it names are the ones that are bound", function()
    setup({ keymaps = { toggle = { "<C-t>", "<A-h>" }, next = false, prev = "<M-b>" } })
    terminal.overview()
    local got = lines()
    assert.equals("<C-t> hide this one", got[4])
    assert.equals("in a terminal only:", got[6])
    assert.equals("Alt-b previous", got[7])
    assert.equals(9, #got)
    press("q")
    setup({ keymaps = { preset = false } })
    terminal.overview()
    assert.equals(3, #lines())
    press("q")
    setup({ keymaps = { prev = false } })
    terminal.overview()
    assert.equals("Alt-n next", lines()[7])
  end)

  it("names new, the digits and the way to the cheatsheet from the settings", function()
    local function text()
      terminal.overview()
      local out = table.concat(lines(), "\n")
      press("q")
      return out
    end
    setup({
      commands = true,
      keymaps = { new = "<A-c>", ["goto"] = "<F%d>", cheatsheet = "<A-s>" },
    })
    local got = text()
    assert.truthy(got:find("Alt-c new one", 1, true), got)
    assert.truthy(got:find("<F1> … <F9> go to that number", 1, true), got)
    assert.truthy(got:find("Alt-s shell cheatsheet (:Terminal cheat)", 1, true), got)
    setup({ commands = true })
    got = text()
    assert.truthy(got:find(":Terminal cheat shell cheatsheet", 1, true), got)
    setup({ keymaps = { new = false, ["goto"] = false, overview = false } })
    got = text()
    for _, gone in ipairs({ "new one", "go to that number", "open or close", "cheat" }) do
      assert.is_nil(got:find(gone, 1, true), got)
    end
  end)

  it("a digit goes there in the window it came from", function()
    terminal.open()
    local win = api.nvim_get_current_win()
    local two = terminal.new()
    terminal.new()
    terminal.overview()
    assert.equals(3, api.nvim_win_get_cursor(0)[1], "on the terminal it came from")
    press("7")
    assert.is_true(overview.is_open(), "there is no 7")
    vim.wait(200, function()
      return #notices > 0
    end)
    assert.truthy(table.concat(notices):find("no terminal 7", 1, true))
    press("2")
    assert.is_false(overview.is_open())
    assert.equals(win, api.nvim_get_current_win())
    assert.equals(two.bufnr, api.nvim_get_current_buf())
    terminal.overview()
    api.nvim_win_set_cursor(0, { 1, 0 })
    press("<CR>")
    assert.equals("main", terminal.list()[1].name)
    assert.equals(terminal.list()[1].bufnr, api.nvim_get_current_buf())
    terminal.overview()
    api.nvim_win_set_cursor(0, { 5, 0 })
    press("<CR>")
    assert.is_true(overview.is_open(), "not a line of a terminal")
  end)

  it("x closes the one on the line; the window shows the next, and the last one ends it", function()
    terminal.open()
    local win = api.nvim_get_current_win()
    terminal.new()
    jobs.settle()
    terminal.overview()
    press("x")
    assert.same({ "[1] main running" }, { lines()[1] })
    assert.equals(1, #terminal.list())
    assert.equals(terminal.list()[1].bufnr, api.nvim_win_get_buf(win))
    tick()
    assert.is_true(overview.is_open())
    jobs.settle()
    press("x")
    assert.is_false(overview.is_open())
    assert.is_false(api.nvim_win_is_valid(win))
    assert.equals(0, #terminal.list())
  end)

  it("plus, and the keys of the terminals, work in it as well", function()
    terminal.open()
    local win = api.nvim_get_current_win()
    terminal.overview()
    press("+")
    assert.equals("2", terminal.list()[2].name)
    assert.equals(terminal.list()[2].bufnr, api.nvim_win_get_buf(win))
    terminal.overview()
    press("<A-n>")
    assert.equals(terminal.list()[1].bufnr, api.nvim_win_get_buf(win))
    terminal.overview()
    press("<A-+>")
    assert.equals(3, #terminal.list())
    terminal.overview()
    press("<A-h>")
    assert.is_false(api.nvim_win_is_valid(win), "hidden")
  end)

  it("q, <Esc>, its own key and a second call close it and go back", function()
    local before = api.nvim_get_current_win()
    for _, close in ipairs({ "q", "<Esc>", "<A-?>" }) do
      terminal.overview()
      assert.equals("no terminal yet", lines()[1])
      press(close)
      assert.is_false(overview.is_open())
      assert.equals(before, api.nvim_get_current_win())
      assert.equals(1, #api.nvim_list_wins())
    end
    terminal.overview()
    terminal.overview()
    assert.equals(1, #api.nvim_list_wins())
  end)

  it("goes back to where it was opened, whatever window was in between", function()
    vim.cmd("split")
    local origin = api.nvim_get_current_win()
    terminal.overview()
    local own = api.nvim_get_current_win()
    vim.cmd("2wincmd w")
    assert.not_equals(origin, api.nvim_get_current_win())
    api.nvim_set_current_win(own)
    press("q")
    assert.equals(origin, api.nvim_get_current_win())
  end)

  it("goes when the cursor leaves it, and does not take the cursor back", function()
    vim.cmd("split")
    local origin = api.nvim_get_current_win()
    terminal.overview()
    vim.cmd("wincmd b")
    if vim.bo.filetype == "terminal-overview" then
      vim.cmd("2wincmd w")
    end
    local there = api.nvim_get_current_win()
    tick()
    assert.not_equals(origin, there)
    assert.is_false(overview.is_open())
    assert.equals(there, api.nvim_get_current_win())
    assert.equals(2, #api.nvim_list_wins())
  end)

  it("follows what the terminals do while it is open", function()
    terminal.open({ layout = "split" })
    terminal.overview()
    terminal.open({ name = "late", focus = false, layout = "split" })
    tick()
    assert.equals("2 late running", lines()[2])
    local height = api.nvim_win_get_height(0)
    assert.equals(#lines(), height)
  end)

  it("goes on in terminal mode where that was on, never in a terminal that ended", function()
    terminal.open()
    local _, _, job = terminal.run(jobs.exit_with(1), { direct = true, name = "job" })
    assert.is_true(jobs.wait(function()
      return job.exited == true
    end))
    terminal.toggle()
    terminal.open()
    local commands = {}
    local original = { vim.cmd, api.nvim_get_mode }
    -- Test doubles: the mode a spec cannot be in, and what is done about it; restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.cmd = function(command, ...)
      commands[#commands + 1] = command
      return original[1](command, ...)
    end
    local ok, err = pcall(function()
      ---@diagnostic disable-next-line: duplicate-set-field
      api.nvim_get_mode = function()
        return { mode = "t", blocking = false }
      end
      terminal.overview()
      press("q")
      assert.same({ "startinsert" }, commands)
      terminal.overview()
      ---@diagnostic disable-next-line: duplicate-set-field
      api.nvim_get_mode = function()
        return { mode = "n", blocking = false }
      end
      press("2")
      assert.equals(job.bufnr, api.nvim_get_current_buf())
      assert.same({ "startinsert" }, commands)
    end)
    -- Restore the originals.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.cmd, api.nvim_get_mode = original[1], original[2]
    vim.cmd("stopinsert")
    assert(ok, err)
  end)

  it("a text lock is an answer, not an error", function()
    local result
    vim.keymap.set("n", "<Plug>(overview-spec)", function()
      result = { pcall(terminal.overview) }
      return ""
    end, { expr = true })
    api.nvim_feedkeys(vim.keycode("<Plug>(overview-spec)"), "x", false)
    vim.keymap.del("n", "<Plug>(overview-spec)")
    assert.same({ true, false }, { result[1], result[2] })
    assert.truthy(result[3]:find("E565", 1, true), result[3])
    assert.is_false(overview.is_open())
  end)

  it("fits a small editor", function()
    local columns, height = vim.o.columns, vim.o.lines
    vim.o.columns, vim.o.lines = 24, 8
    terminal.open({ layout = "split" })
    terminal.overview()
    local config = api.nvim_win_get_config(0)
    vim.o.columns, vim.o.lines = columns, height
    assert.is_true(config.width <= 22 and config.height <= 4, vim.inspect(config))
  end)

  it("a key a global action has stays with it, and the overview says so", function()
    setup({ keymaps = { cheatsheet = "<M-?>", toggle = { "<A-h>", "<A-3>" } } })
    local h = terminal.open({ layout = "split" })
    local maps = {}
    for _, map in ipairs(api.nvim_buf_get_keymap(h.bufnr, "t")) do
      maps[map.lhs] = true
    end
    assert.is_nil(maps["<M-?>"])
    assert.is_nil(maps["<M-3>"])
    assert.is_true(maps["<M-2>"] and maps["<M-n>"])
    assert.truthy(vim.fn.maparg("<A-?>", "t", false, true).desc:find("heatsheet", 1, true))
    -- a click still opens it, so the winbar keeps the sign; a frame does not
    assert.truthy(vim.wo[0].winbar:find("?", 1, true))
    jobs.settle()
    terminal.hide()
    terminal.open({ layout = "float" })
    assert.is_nil(vim.inspect(api.nvim_win_get_config(0).title):find("?", 1, true))
    terminal.overview()
    local text = table.concat(lines(), "\n")
    assert.truthy(
      text:find("Alt-? is the key of `cheatsheet`, so `overview` has none", 1, true),
      text
    )
    assert.truthy(text:find("Alt-3 is the key of `toggle`, so `goto` has none", 1, true), text)
  end)

  it("a click on the question mark opens it", function()
    terminal.open({ layout = "split" })
    local win = api.nvim_get_current_win()
    local bar = require("terminal.bar")
    local click = vim.wo[win].winbar:match("%%(%d+)@[^@]+@%%#TerminalBarHint#%?")
    local original = vim.fn.getmousepos
    -- Test double: the mouse is over the winbar of the terminal; restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.getmousepos = function()
      return { winid = win }
    end
    local what = tonumber(click)
    ---@cast what integer
    bar.click(what, 1, "l")
    -- Restore the original.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.getmousepos = original
    tick()
    assert.is_true(overview.is_open())
  end)
end)
