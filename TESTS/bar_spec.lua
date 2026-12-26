---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/bar_spec.lua -- the bar with the name and the numbers: what fits into a width, and where it
-- is shown (the frame of a float, the winbar of any other window).

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")
local fakes = dofile(here .. "/support/fakes.lua")

local api = vim.api
local is_windows = vim.fn.has("win32") == 1

describe("terminal.core.bar_text", function()
  local bar_text = require("terminal.core.bar_text")
  local symbols = require("terminal.config.DEFAULTS").tabs.symbols

  ---@param width integer
  ---@param opts? table
  ---@return string text
  ---@return Terminal.BarPart[] parts
  local function fit(width, opts)
    local parts = bar_text.fit(vim.tbl_extend("force", {
      width = width,
      fill = "─",
      symbols = symbols,
      name = "main",
      hints = { { text = "+", kind = "hint" }, { text = "?", kind = "hint" } },
      tabs = {
        { number = 1 },
        { number = 2, active = true },
        { number = 3, state = "output" },
        { number = 4, state = "exited" },
        { number = 5, state = "pane" },
      },
    }, opts or {}))
    local out = {}
    for _, part in ipairs(parts) do
      out[#out + 1] = part.text
    end
    return table.concat(out), parts
  end

  it("name on the left, numbers with their signs and the hints on the right", function()
    local text, parts = fit(44)
    assert.equals("─ main ─────────── 1  [2]  3*  4x  5^  + ? ─", text)
    local kinds = {}
    for _, part in ipairs(parts) do
      if part.kind ~= "fill" and part.kind ~= "gap" then
        kinds[#kinds + 1] = part.kind
      end
    end
    assert.same({ "name", "number", "active", "output", "exited", "pane", "hint", "hint" }, kinds)
  end)

  it("drops the hints first, then shortens the name, then the numbers, then the name", function()
    local seven = {}
    for n = 1, 7 do
      seven[n] = { number = n, active = n == 5, state = n == 6 and "output" or nil }
    end
    local steps = {}
    for width = 60, 1, -1 do
      local text = fit(width, { name = "docs/api/", tabs = seven })
      assert.equals(width, vim.fn.strdisplaywidth(text), text)
      local step = (text:gsub("─", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
      if steps[#steps] ~= step then
        steps[#steps + 1] = step
      end
    end
    assert.same({
      "docs/api/ 1 2 3 4 [5] 6* 7 + ?",
      "docs/api/ 1 2 3 4 [5] 6* 7",
      "docs/ap… 1 2 3 4 [5] 6* 7",
      "docs/a… 1 2 3 4 [5] 6* 7",
      "docs/… 1 2 3 4 [5] 6* 7",
      "docs… 1 2 3 4 [5] 6* 7",
      "doc… 1 2 3 4 [5] 6* 7",
      "doc… ‹ 3 4 [5] 6* 7",
      "doc… ‹ 4 [5] 6* 7",
      "doc… ‹ 3 4 [5] ›",
      "doc… ‹ 4 [5] ›",
      "doc… ‹ [5] ›",
      "doc… [5]",
      "‹ 4 [5] ›",
      "‹ [5] ›",
      "[5]",
      "",
    }, steps)
  end)

  it("keeps the name beside the active number in a narrow window", function()
    local many = {}
    for n = 1, 7 do
      many[n] = { number = n, active = n == 5 }
    end
    assert.equals("─ doc… ─ ‹ [5] › ─", (fit(18, { name = "docs/api/", tabs = many })))
    assert.equals("─ doc… ─ [5] ─", (fit(14, { name = "docs/api/", tabs = many })))
    -- too narrow for both: the numbers take the room of the name
    assert.equals("─ ‹ 4 [5] › ─", (fit(13, { name = "docs/api/", tabs = many })))
  end)

  it("counts cells, not bytes, and keeps a wide character whole", function()
    assert.equals("日本…", bar_text.shorten("日本語の端末", 5, "…"))
    assert.equals("日本…", bar_text.shorten("日本語の端末", 6, "…"))
    assert.equals("main", bar_text.shorten("main", 4, "…"))
    for width = 1, 40 do
      local text = fit(width, { name = "日本語の端末" })
      assert.equals(width, vim.fn.strdisplaywidth(text), text)
    end
  end)

  it("a name cannot bring a line break or an escape sequence into the frame", function()
    local text = fit(60, { name = "a\n\27[31mb" })
    assert.is_nil(text:find("%c"))
    assert.equals(60, vim.fn.strdisplaywidth(text))
    assert.is_nil(fit(30, { name = " \t", tabs = {} }):find(" ", 1, true))
  end)

  it("without numbers the name stands alone, without a name the numbers do", function()
    assert.equals("─ main ─────", fit(12, { tabs = {} }))
    assert.equals("─ m… ─", fit(6, { tabs = {} }))
    assert.equals(
      "───── 1  [2] ─",
      fit(14, {
        name = false,
        hints = {},
        tabs = { { number = 1 }, { number = 2, active = true } },
      })
    )
  end)
end)

describe("terminal.bar", function()
  local terminal, bar, notices
  local original_notify = vim.notify
  local columns = vim.o.columns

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
    bar = require("terminal.bar")
    setup()
  end)

  after_each(function()
    jobs.settle()
    terminal.teardown()
    vim.o.columns = columns
    vim.o.winbar = ""
    vim.cmd("silent! tabonly")
    vim.cmd("silent! only")
    vim.wo.winbar = ""
    -- Restore the original.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = original_notify
  end)

  --- Let what was scheduled happen.
  local function tick()
    vim.wait(30)
  end

  ---@param win? integer
  ---@return string
  local function title(win)
    local out = {}
    for _, chunk in ipairs(api.nvim_win_get_config(win or 0).title or {}) do
      out[#out + 1] = chunk[1]
    end
    return table.concat(out)
  end

  ---@param win? integer
  ---@return string
  local function raw_winbar(win)
    return api.nvim_get_option_value("winbar", { win = win or 0, scope = "local" })
  end

  --- What the winbar shows.
  ---@param win? integer
  ---@return string
  local function winbar(win)
    win = win or api.nvim_get_current_win()
    return api.nvim_eval_statusline(vim.wo[win].winbar, { winid = win, use_winbar = true }).str
  end

  --- The words of a bar: strokes gone, one blank between them.
  ---@param text string
  ---@return string
  local function words(text)
    return (text:gsub("─", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
  end

  describe("in the frame of a float", function()
    it("is as wide as the window and starts at its left", function()
      terminal.open()
      assert.equals("main 1 + ?", words(title()))
      terminal.new()
      assert.equals("2 1 [2] + ?", words(title()))
      assert.equals(api.nvim_win_get_width(0), vim.fn.strdisplaywidth(title()))
      assert.equals("left", api.nvim_win_get_config(0).title_pos)
      assert.truthy(vim.startswith(title(), "─ 2 ──"), title())
      assert.equals("", raw_winbar())
    end)

    it("draws the line of the border it has, in the colour of the border", function()
      for border, char in pairs({ single = "─", double = "═", solid = " " }) do
        setup({ float = { border = border } })
        terminal.open({ name = border })
        assert.truthy(vim.startswith(title(), char .. " " .. border .. " " .. char), title())
        jobs.settle()
        terminal.hide({ name = border })
      end
      setup({ float = { border = { "+", { "=", "ErrorMsg" }, "+", "|" } } })
      terminal.open({ name = "own" })
      local first = api.nvim_win_get_config(0).title[1]
      assert.same({ "=", { "NormalFloat", "ErrorMsg" } }, { first[1], first[2] })
      jobs.settle()
      terminal.hide({ name = "own" })
      setup({ float = { border = "single" } })
      terminal.open({ name = "own" })
      local config = api.nvim_win_get_config(0)
      assert.same({ "NormalFloat", "FloatBorder" }, config.title[1][2])
      assert.same(
        { "NormalFloat", "FloatBorder", "TerminalBarName" },
        config.title[2][2],
        "on the ground of the float"
      )
      vim.wo[0].winhighlight = "Normal:Visual,FloatBorder:Special"
      bar.refresh()
      assert.same({ "Visual", "Special" }, api.nvim_win_get_config(0).title[1][2])
    end)

    it("goes to the winbar when the frame has no line at the top", function()
      for _, border in ipairs({ "none", "shadow", { "", "", "", "|" } }) do
        setup({ float = { border = border } })
        terminal.open()
        assert.equals("main 1 + ?", words(winbar()), vim.inspect(border))
        jobs.settle()
        terminal.hide()
      end
    end)

    it("fits the window again when the editor changes its size", function()
      terminal.open()
      local before = api.nvim_win_get_width(0)
      vim.o.columns = 40
      api.nvim_exec_autocmds("VimResized", {})
      tick()
      assert.is_true(api.nvim_win_get_width(0) < before)
      assert.equals(api.nvim_win_get_width(0), vim.fn.strdisplaywidth(title()))
      api.nvim_win_set_config(0, { width = 20 })
      api.nvim_exec_autocmds("WinResized", {})
      tick()
      assert.equals(20, vim.fn.strdisplaywidth(title()))
    end)

    it("names a run by its title, and nobody when the title is switched off", function()
      terminal.run(jobs.sleeper(), { direct = true, name = "lg", title = "Git" })
      assert.equals("Git 2 + ?", words(title()))
      setup({ float = { title = false } })
      assert.equals("2 + ?", words(title()))
      setup({ tabs = { show_name = false } })
      assert.equals("2 + ?", words(title()))
    end)
  end)

  describe("in the winbar", function()
    it("of a split, a vsplit and a tab, without strokes", function()
      for _, layout in ipairs({ "split", "vsplit", "tab" }) do
        terminal.open({ name = layout, layout = layout })
        assert.is_nil(winbar():find("─", 1, true))
        assert.truthy(vim.startswith(winbar(), "  " .. layout .. " "), winbar())
      end
      assert.equals("tab 2 3 [4] + ?", words(winbar()))
      assert.equals("", vim.go.winbar, "the global one is not touched")
    end)

    it("masks a percent sign in the name", function()
      terminal.open({ name = "50%#Error#%{1+1}", layout = "split" })
      assert.equals("50%#Error#%{1+1} 2 + ?", words(winbar()))
    end)

    it("leaves the one the window has, also after a switch", function()
      terminal.open({ layout = "split" })
      vim.wo[0][0].winbar = "mine"
      bar.refresh()
      assert.equals("mine", raw_winbar())
      terminal.new()
      assert.equals("mine", raw_winbar())
      terminal.switch(1)
      assert.equals("mine", raw_winbar())
      vim.wo[0][0].winbar = ""
      bar.refresh()
      assert.equals("main [1] 2 + ?", words(winbar()))
    end)

    it("goes when the window shows something else, and the global one is back", function()
      vim.o.winbar = "global"
      terminal.open({ layout = "split" })
      assert.equals("main 1 + ?", words(winbar()))
      vim.cmd("enew")
      tick()
      assert.equals("", raw_winbar())
      assert.equals("global", winbar())
      vim.cmd("buffer " .. terminal.list()[1].bufnr)
      tick()
      assert.equals("main 1 + ?", words(winbar()))
    end)

    it("one of ours that a session file left in another window is taken away", function()
      terminal.open({ layout = "split" })
      local text = raw_winbar()
      vim.cmd("wincmd p")
      vim.wo[0][0].winbar = text
      bar.refresh()
      assert.equals("", raw_winbar())
    end)

    it("counts as a change of the layout only when it appears or goes", function()
      assert.is_function(bar.on_resize, "the native backend listens")
      local count = 0
      bar.on_resize = function()
        count = count + 1
      end
      terminal.open({ layout = "split" })
      assert.equals(1, count)
      terminal.open({ name = "b", focus = false, layout = "float" })
      bar.refresh()
      assert.equals(1, count)
      setup({ tabs = { winbar = false } })
      bar.on_resize = nil
      assert.equals("", raw_winbar())
    end)

    it("a click goes to that terminal, and the plus starts one", function()
      local main = terminal.open({ layout = "split" })
      local win = api.nvim_get_current_win()
      local two = terminal.new()
      assert.truthy(raw_winbar():find("%1@v:lua.require'terminal.bar'.click@", 1, true))
      vim.cmd("wincmd p")
      local original = vim.fn.getmousepos
      -- Test double: the mouse is over the winbar of the terminal; restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.getmousepos = function()
        return { winid = win }
      end
      local ok, err = pcall(function()
        bar.click(1, 1, "r")
        bar.click(0, 1, "l")
        tick()
        assert.equals(two.bufnr, api.nvim_win_get_buf(win))
        bar.click(1, 1, "l")
        tick()
        assert.equals(main.bufnr, api.nvim_win_get_buf(win))
        assert.equals(win, api.nvim_get_current_win())
        local plus = raw_winbar():match("%%(%d+)@[^@]+@%%#TerminalBarHint#%+")
        bar.click(tonumber(plus), 1, "l")
        tick()
      end)
      -- Restore the original.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.getmousepos = original
      assert(ok, err)
      assert.equals(3, #terminal.list())
      assert.equals("3 1 2 [3] + ?", words(winbar(win)))
    end)
  end)

  describe("the signs", function()
    it("a terminal that ended has one, on the screen and off it", function()
      terminal.open()
      local _, _, job = terminal.run(jobs.exit_with(1), { direct = true, name = "job" })
      assert.is_true(jobs.wait(function()
        return job.exited == true
      end))
      tick()
      assert.equals("job 1 [2x] + ?", words(title()))
      terminal.toggle()
      terminal.open()
      assert.equals("main [1] 2x + ?", words(title()))
      assert.equals(
        "TerminalBarExited",
        vim.iter(api.nvim_win_get_config(0).title):find(function(c)
          return c[1] == "2x"
        end)[2][3]
      )
    end)

    it("a lone terminal that ended shows it too", function()
      local _, _, job = terminal.run(jobs.exit_with(1), { direct = true, name = "job" })
      assert.is_true(jobs.wait(function()
        return job.exited == true
      end))
      tick()
      assert.equals("job [2x] + ?", words(title()))
    end)

    it("a pane of a multiplexer has its own, and is gone with the pane", function()
      local wezterm = require("terminal.backends.wezterm")
      local saved = { wezterm.default_runner, wezterm.available }
      wezterm.default_runner = fakes.wezterm()
      -- A stand-in; the original is restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      wezterm.available = function()
        return true, nil
      end
      terminal.open({ name = "b", focus = false, layout = "split" })
      jobs.settle()
      local ok, err = terminal.pin({ name = "b" }, { backend = "wezterm" })
      local main = terminal.open({ layout = "split" })
      tick()
      local win = vim.fn.win_findbuf(main.bufnr)[1]
      local with = words(winbar(win))
      terminal.close({ name = "b" })
      tick()
      local without = words(winbar(win))
      -- Restore the originals.
      wezterm.default_runner, wezterm.available = saved[1], saved[2]
      assert.is_true(ok, err)
      assert.equals("main [1] 2^ + ?", with)
      assert.equals("main 1 + ?", without)
    end)

    --- Prints "early" at once, "late" when the file `go` appears, and goes on running.
    ---@param go string
    ---@return string[]
    local function prints_when(go)
      return {
        "sh",
        "-c",
        'echo early; while [ ! -e "$1" ]; do sleep 0.05; done; echo late; sleep 60',
        "sh",
        go,
      }
    end

    it("output since the terminal was left has one, until it is seen", function()
      if is_windows then
        print("n/a  the job is a POSIX shell script")
        return
      end
      local go = vim.fn.tempname()
      local _, _, job =
        terminal.run(prints_when(go), { direct = true, name = "job", session = false })
      assert.is_true(jobs.wait(function()
        return jobs.shows(job.bufnr, "early")
      end))
      terminal.toggle()
      terminal.open()
      vim.wait(200)
      assert.equals("main [1] 2 + ?", words(title()))
      vim.fn.writefile({}, go)
      assert.is_true(
        jobs.wait(function()
          return words(title()) == "main [1] 2* + ?"
        end),
        title()
      )
      terminal.switch(2)
      assert.equals("job 1 [2] + ?", words(title()))
      terminal.switch(1)
      assert.equals("main [1] 2 + ?", words(title()))
    end)

    --- Run `fn(clock)` with `vim.uv.hrtime` standing still; `clock.ms` moves it.
    ---@param fn fun(clock: { ms: number })
    local function with_clock(fn)
      local original = vim.uv.hrtime
      local clock = { ms = 5000 }
      -- Test double: how long a loaded machine takes must not decide; restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.uv.hrtime = function()
        -- `vim.wait` is Lua from Neovim 0.13 on and measures with this clock: it would never end
        if debug.getinfo(2, "S").source:find("vim/_core/", 1, true) then
          return original()
        end
        return clock.ms * 1e6
      end
      local ok, err = pcall(fn, clock)
      -- Restore the original.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.uv.hrtime = original
      assert(ok, err)
    end

    it(
      "what was still to be drawn when it was left does not count, each time it is left",
      function()
        if is_windows then
          print("n/a  the job is a POSIX shell script")
          return
        end
        with_clock(function(clock)
          local go = vim.fn.tempname()
          local _, _, job = terminal.run(prints_when(go), { direct = true, name = "job" })
          terminal.toggle()
          assert.is_true(jobs.wait(function()
            return jobs.shows(job.bufnr, "early")
          end))
          clock.ms = clock.ms + 1000
          terminal.toggle()
          tick()
          terminal.toggle()
          tick()
          vim.fn.writefile({}, go)
          assert.is_true(jobs.wait(function()
            return jobs.shows(job.bufnr, "late")
          end))
          tick()
          assert.is_nil(job.unseen)
        end)
      end
    )

    it("the first prompt of a shell nobody has seen does not count, what follows does", function()
      if is_windows then
        print("n/a  the job is a POSIX shell script")
        return
      end
      with_clock(function(clock)
        local first, go = vim.fn.tempname(), vim.fn.tempname()
        local script = prints_when(go)
        script[3] = 'while [ ! -e "$2" ]; do sleep 0.05; done; echo first; sleep 0.3; ' .. script[3]
        script[6] = first
        setup({ shell = script })
        local h = terminal.open({ focus = false, layout = "split" })
        terminal.hide()
        tick()
        clock.ms = clock.ms + 1000
        vim.fn.writefile({}, first)
        assert.is_true(jobs.wait(function()
          return jobs.shows(h.bufnr, "early")
        end))
        tick()
        assert.is_nil(h.unseen, "a prompt drawn in two pieces")
        clock.ms = clock.ms + 1000
        vim.fn.writefile({}, go)
        assert.is_true(jobs.wait(function()
          return h.unseen == true
        end))
      end)
    end)

    it("one that is on the screen has none, without the cursor in it either", function()
      if is_windows then
        print("n/a  the job is a POSIX shell script")
        return
      end
      local go = vim.fn.tempname()
      local _, _, job =
        terminal.run(prints_when(go), { direct = true, name = "job", layout = "split" })
      terminal.toggle()
      vim.wait(150)
      terminal.toggle()
      vim.cmd("wincmd p")
      vim.fn.writefile({}, go)
      assert.is_true(jobs.wait(function()
        return jobs.shows(job.bufnr, "late")
      end))
      tick()
      assert.is_nil(job.unseen)
      assert.is_false(job.watched, "nobody listens any more")
    end)
  end)

  describe("the settings", function()
    it("switch the parts off, and a second setup brings them back", function()
      terminal.open()
      setup({ tabs = { enable = false } })
      assert.equals(" main ", title())
      assert.equals("center", api.nvim_win_get_config(0).title_pos)
      setup()
      assert.equals("main 1 + ?", words(title()))
      setup({ tabs = { float = false } })
      assert.equals(" main ", title())
      assert.equals("", raw_winbar(), "not in the winbar instead")
      setup({ tabs = { show_hints = false } })
      assert.equals("main", words(title()))
      terminal.new()
      assert.equals("2 1 [2]", words(title()))
      setup({ tabs = { symbols = { active_left = "<", active_right = ">", new = "neu" } } })
      assert.equals("2 1 <2> neu ?", words(title()))
      jobs.settle()
      terminal.teardown()
      setup({ tabs = { enable = false } })
      terminal.open({ layout = "split" })
      assert.equals("", raw_winbar())
    end)

    it("a sign with a line break or of a page is refused", function()
      setup({ tabs = { symbols = { new = "a\nb", output = "far too long" }, nope = true } })
      vim.wait(200, function()
        return #notices > 0
      end)
      local said = table.concat(notices, "\n")
      assert.truthy(said:find("tabs.symbols.new", 1, true), said)
      assert.truthy(said:find("tabs.symbols.output", 1, true), said)
      assert.truthy(said:find("tabs.nope", 1, true), said)
      terminal.open()
      assert.equals("main 1 + ?", words(title()))
    end)

    it("a plus without its key is left out of a frame, not of a winbar", function()
      setup({ keymaps = { new = false, overview = false } })
      terminal.open()
      assert.equals("main", words(title()))
      jobs.settle()
      terminal.hide()
      terminal.open({ layout = "split" })
      assert.equals("main 1 + ?", words(winbar()))
    end)

    it("the colours are links a colour scheme can set, and come back with it", function()
      assert.equals("Title", api.nvim_get_hl(0, { name = "TerminalBarName" }).link)
      api.nvim_set_hl(0, "TerminalBarName", { link = "Error" })
      setup()
      assert.equals("Error", api.nvim_get_hl(0, { name = "TerminalBarName" }).link)
      vim.cmd("highlight clear")
      assert.equals("Title", api.nvim_get_hl(0, { name = "TerminalBarName" }).link)
    end)

    it("the autocommands are there once", function()
      setup()
      setup()
      assert.equals(1, #api.nvim_get_autocmds({ group = "terminal.bar", event = "VimResized" }))
    end)
  end)

  it("a text lock does not make it fail", function()
    terminal.open()
    terminal.open({ name = "b", layout = "split" })
    local ok, err
    vim.keymap.set("n", "<Plug>(bar-spec)", function()
      ok, err = pcall(bar.refresh)
      return ""
    end, { expr = true })
    api.nvim_feedkeys(vim.keycode("<Plug>(bar-spec)"), "x", false)
    vim.keymap.del("n", "<Plug>(bar-spec)")
    assert.is_true(ok, err)
  end)

  it("follows a terminal that comes or goes elsewhere", function()
    terminal.open()
    terminal.open({ name = "b", focus = false, layout = "split" })
    tick()
    assert.equals("main [1] 2 + ?", words(title()))
    jobs.settle()
    terminal.close({ name = "b" })
    tick()
    assert.equals("main 1 + ?", words(title()))
  end)
end)
