---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/projects_spec.lua -- two projects with terminals of the same names and numbers, the working
-- directory in one and the terminal or the overview of the other: what is done is done in the project
-- that is on the screen.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")

local api = vim.api

describe("two projects with the same names", function()
  local terminal, notices, before, a, b
  local original_notify = vim.notify
  local original_getmousepos = vim.fn.getmousepos
  local a_main, a_two, b_main, b_two

  --- A project without git: the working directory alone decides which one a file is in.
  ---@return string dir
  local function project()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
  end

  ---@param dir string
  local function cd(dir)
    vim.cmd.cd(vim.fn.fnameescape(dir))
  end

  local function setup()
    terminal.setup({
      shell = jobs.sleeper(),
      start_insert = false,
      commands = true,
      layout = "split",
      keymaps = {
        toggle = "<A-h>",
        next = "<A-.>",
        prev = "<A-,>",
        new = "<A-+>",
        overview = "<A-?>",
      },
    })
  end

  local function tick()
    vim.wait(30)
  end

  --- Every terminal that lives, as project:name in the order of the numbers.
  ---@return string
  local function alive()
    local out = { a = {}, b = {} }
    for _, h in ipairs(terminal.list(true)) do
      if not h.exited then
        local of = h.root == a_main.root and "a" or "b"
        out[of][#out[of] + 1] = { h.number, of .. ":" .. h.name }
      end
    end
    local names = {}
    for _, of in ipairs({ "a", "b" }) do
      table.sort(out[of], function(x, y)
        return x[1] < y[1]
      end)
      for _, item in ipairs(out[of]) do
        names[#names + 1] = item[2]
      end
    end
    return table.concat(names, " ")
  end

  ---@param lhs string
  local function press(lhs)
    assert.equals("terminal-overview", vim.bo.filetype)
    local map = vim.fn.maparg(lhs, "n", false, true)
    assert(map.callback, "no map for " .. lhs)
    map.callback()
    tick()
  end

  ---@return Terminal.Handle|nil
  local function current()
    for _, h in ipairs(terminal.list(true)) do
      if h.bufnr == api.nvim_get_current_buf() then
        return h
      end
    end
    return nil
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
    before = vim.fn.getcwd()
    a, b = project(), project()
    terminal = require("terminal")
    setup()
    cd(b)
    b_main = terminal.open()
    b_two = terminal.new()
    terminal.toggle()
    cd(a)
    a_main = terminal.open()
    a_two = terminal.new()
    -- The cursor stays in a terminal of a, the working directory is in b.
    cd(b)
    assert.are_not.equal(a_main.root, b_main.root)
    assert.equals("a:main a:2 b:main b:2", alive())
  end)

  after_each(function()
    -- Restore the originals.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.getmousepos = original_getmousepos
    require("terminal.overview").close()
    cd(before)
    jobs.settle()
    terminal.teardown()
    for _, lhs in ipairs({ "<A-h>", "<A-.>", "<A-,>", "<A-+>", "<A-?>" }) do
      pcall(vim.keymap.del, { "n", "t" }, lhs)
    end
    pcall(api.nvim_del_user_command, "Terminal")
    vim.cmd("silent! tabonly")
    vim.cmd("silent! only")
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = original_notify
    vim.fn.delete(a, "rf")
    vim.fn.delete(b, "rf")
  end)

  describe(
    "the overview opened from a file, the working directory in the other project then",
    function()
      before_each(function()
        cd(a)
        terminal.toggle()
        vim.cmd.edit(vim.fn.fnameescape(a .. "/file.txt"))
        assert.is_nil(current())
        terminal.overview()
        cd(b)
      end)

      it("a digit goes to the terminal it shows", function()
        press("1")
        assert.equals(a_main, current())
      end)

      it("<CR> goes to the terminal it shows", function()
        api.nvim_win_set_cursor(0, { 2, 0 })
        press("<CR>")
        assert.equals(a_two, current())
      end)

      it("plus starts one in the project it shows", function()
        press("+")
        assert.equals("a:main a:2 a:3 b:main b:2", alive())
        assert.equals(a_main.root, current().cwd)
      end)

      it("x closes the terminal it shows", function()
        api.nvim_win_set_cursor(0, { 1, 0 })
        press("x")
        assert.equals("a:2 b:main b:2", alive())
      end)

      it("the keys for next, previous and toggle bring back the one in use there", function()
        for _, key in ipairs({ "<A-.>", "<A-,>", "<A-h>" }) do
          press(key)
          assert.equals(a_two, current(), key)
          cd(a)
          terminal.toggle()
          assert.is_nil(current())
          terminal.overview()
          cd(b)
        end
      end)

      it("next and toggle start the first terminal there when none is left", function()
        for _, key in ipairs({ "<A-.>", "<A-h>" }) do
          terminal.close({ name = "main" })
          terminal.close({ name = "2" })
          assert.equals("b:main b:2", alive())
          press(key)
          assert.equals("a:main b:main b:2", alive(), key)
          assert.equals(a_main.root, current().root)
          assert.equals(a_main.root, current().cwd)
          cd(a)
          terminal.toggle()
          terminal.overview()
          cd(b)
        end
      end)

      it("a second setup leaves its keys alone", function()
        local desc = vim.fn.maparg("<A-.>", "n", false, true).desc
        setup()
        assert.equals(desc, vim.fn.maparg("<A-.>", "n", false, true).desc)
        press("<A-.>")
        assert.equals(a_two, current())
      end)

      it("a command given in it is about its project", function()
        vim.cmd("Terminal close main")
        assert.equals("a:2 b:main b:2", alive())
      end)
    end
  )

  describe("the overview opened from a terminal", function()
    --- What becomes of the window it was opened from.
    local origins = {
      { "with its window as it was", function() end },
      {
        "with its window gone",
        function(win)
          api.nvim_win_close(win, true)
        end,
      },
      {
        "with a file in its window",
        function(win)
          api.nvim_win_set_buf(win, api.nvim_create_buf(true, false))
        end,
      },
      {
        "with a terminal of the other project in its window",
        function(win)
          api.nvim_win_set_buf(win, b_two.bufnr)
        end,
      },
    }

    it("x closes the terminal on the line, not its namesake", function()
      terminal.overview()
      api.nvim_win_set_cursor(0, { 1, 0 })
      press("x")
      assert.equals("a:2 b:main b:2", alive())
      press("x")
      assert.equals("b:main b:2", alive())
    end)

    it("x on a terminal that has gone meanwhile closes nothing and says so", function()
      terminal.overview()
      api.nvim_win_set_cursor(0, { 1, 0 })
      -- The line is not drawn again yet: what the terminals do comes to the screen a moment later.
      require("terminal.bar").on_refresh = nil
      assert.is_true((terminal.close({ name = "main" })))
      press("x")
      assert.equals("a:2 b:main b:2", alive())
      assert.truthy(table.concat(notices, "\n"):find("'main' is gone", 1, true))
    end)

    for _, origin in ipairs(origins) do
      local how, change = origin[1], origin[2]
      for _, key in ipairs({ "1", "<CR>", "+", "<A-+>", "<A-.>", "<A-,>" }) do
        it(("%s stays in its project, %s"):format(key, how), function()
          local win = api.nvim_get_current_win()
          terminal.overview()
          api.nvim_win_set_cursor(0, { 1, 0 })
          change(win)
          press(key)
          assert.equals(a_main.root, current() and current().root)
          if key == "1" or key == "<CR>" then
            assert.equals(a_main, current())
          end
          local new = key:find("+", 1, true) and " a:3" or ""
          assert.equals("a:main a:2" .. new .. " b:main b:2", alive())
        end)
      end
    end

    it("the toggle key hides its terminal, or brings it back when it is away", function()
      terminal.overview()
      press("<A-h>")
      assert.is_nil(current())
      assert.equals(-1, vim.fn.bufwinid(a_two.bufnr))
      cd(a)
      terminal.open({ name = "2" })
      cd(b)
      local win = api.nvim_get_current_win()
      terminal.overview()
      api.nvim_win_set_buf(win, b_two.bufnr)
      press("<A-h>")
      assert.equals(a_two, current())
      assert.equals("a:main a:2 b:main b:2", alive())
    end)
  end)

  describe("a click in the bar", function()
    local win

    ---@param what integer
    ---@param meanwhile? fun() Between the click and what it does
    local function click(what, meanwhile)
      -- Test double: the mouse is over the winbar of that window; restored in after_each.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.getmousepos = function()
        return { winid = win }
      end
      require("terminal.bar").click(what, 1, "l")
      if meanwhile then
        meanwhile()
      end
      tick()
    end

    --- The numbers of the plus and the question mark, as the bar has them.
    ---@return integer plus
    ---@return integer question
    local function buttons()
      local raw = vim.wo[win].winbar
      local plus = raw:match("%%(%d+)@[^@]+@%%#TerminalBarHint#%+")
      local question = raw:match("%%(%d+)@[^@]+@%%#TerminalBarHint#%?")
      return assert(tonumber(plus), raw), assert(tonumber(question), raw)
    end

    before_each(function()
      win = api.nvim_get_current_win()
      tick()
      vim.cmd("wincmd p")
      assert.is_nil(current())
    end)

    it("goes to the terminal, starts one and lists those of the window's project", function()
      local plus, question = buttons()
      click(1)
      assert.equals(a_main, current())
      click(plus)
      assert.equals("a:main a:2 a:3 b:main b:2", alive())
      click(question)
      api.nvim_win_set_cursor(0, { 1, 0 })
      press("x")
      assert.equals("a:2 a:3 b:main b:2", alive())
    end)

    it("on a number means that project also when the window shows another one by then", function()
      click(1, function()
        api.nvim_win_set_buf(win, b_two.bufnr)
      end)
      assert.equals(a_main, current())
    end)

    it("on the plus means that project also when the window shows another one by then", function()
      local plus = buttons()
      click(plus, function()
        api.nvim_win_set_buf(win, b_two.bufnr)
      end)
      assert.equals("a:main a:2 a:3 b:main b:2", alive())
    end)

    it("on a window that has gone by then does nothing and says so", function()
      local plus = buttons()
      click(plus, function()
        api.nvim_win_close(win, true)
      end)
      assert.equals("a:main a:2 b:main b:2", alive())
      assert.truthy(table.concat(notices, "\n"):find("window that was clicked", 1, true))
    end)

    it("shows its overview in place of the one of the other project", function()
      local _, question = buttons()
      terminal.overview() -- (b: the cursor is in no terminal)
      click(question)
      api.nvim_win_set_cursor(0, { 1, 0 })
      press("x")
      assert.equals("a:2 b:main b:2", alive())
    end)
  end)

  describe("a name given in a terminal", function()
    it("close, hide and send mean the terminal of its project", function()
      local sent = {}
      local original = api.nvim_chan_send
      local original_fn = vim.fn.chansend
      -- Test doubles: which job something is sent to; restored below.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.chansend = function(id, data)
        sent[#sent + 1] = id
        return #data
      end
      ---@diagnostic disable-next-line: duplicate-set-field
      api.nvim_chan_send = function(id)
        sent[#sent + 1] = id
      end
      local ok, err = pcall(terminal.send, "x", { name = "2" })
      -- Restore the originals.
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.chansend = original_fn
      ---@diagnostic disable-next-line: duplicate-set-field
      api.nvim_chan_send = original
      assert(ok, err)
      assert.same({ vim.bo[a_two.bufnr].channel }, sent)
      assert.is_true((terminal.close({ name = "main" })))
      assert.equals("a:2 b:main b:2", alive())
      assert.is_true((terminal.hide({ name = "2" })))
      assert.equals(-1, vim.fn.bufwinid(a_two.bufnr))
    end)

    it("the commands do so too", function()
      vim.cmd("Terminal close main")
      assert.equals("a:2 b:main b:2", alive())
      vim.cmd("Terminal hide 2")
      assert.equals(-1, vim.fn.bufwinid(a_two.bufnr))
    end)
  end)
end)
