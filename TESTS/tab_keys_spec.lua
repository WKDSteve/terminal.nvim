---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/tab_keys_spec.lua -- the plain keys in a terminal (`+`, `-`, `?`, Ctrl-+, Ctrl-?), the question before
-- one is closed, the name asked for, and `rename`.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or "."
local jobs = dofile(here .. "/support/jobs.lua")

local api = vim.api

describe("the plain keys of a terminal", function()
  local terminal, notices, dialog
  local original_notify = vim.notify
  local original = {}

  ---@param opts? table
  local function setup(opts)
    terminal.setup(vim.tbl_deep_extend("force", {
      shell = jobs.sleeper(),
      start_insert = false,
      commands = false,
      layout = "split",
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
    dialog = require("lib.nvim.ui.dialog")
    original.confirm, original.input = dialog.confirm, dialog.input
    terminal = require("terminal")
    setup()
  end)

  after_each(function()
    dialog.confirm, dialog.input = original.confirm, original.input
    jobs.settle()
    terminal.teardown()
    vim.cmd("silent! tabonly")
    vim.cmd("silent! only")
    -- Restore the original.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = original_notify
  end)

  --- The names of the project's terminals.
  ---@return string
  local function names()
    local out = {}
    for _, h in ipairs(terminal.list()) do
      out[#out + 1] = h.name
    end
    return table.concat(out, ",")
  end

  ---@param mode string
  ---@param lhs string
  ---@return table map The buffer-local map of this plugin, or an empty table
  local function own(mode, lhs)
    local wanted = vim.keycode(lhs)
    for _, map in ipairs(api.nvim_buf_get_keymap(0, mode)) do
      if vim.keycode(map.lhs) == wanted and vim.startswith(map.desc or "", "terminal: ") then
        return map
      end
    end
    return {}
  end

  ---@param word string
  ---@return boolean
  local function said(word)
    vim.wait(200, function()
      return #notices > 0
    end)
    return table.concat(notices, "\n"):find(word, 1, true) ~= nil
  end

  --- Answer the next question with `yes`; the questions asked are collected.
  ---@param yes boolean
  ---@return table[] asked
  local function answer(yes)
    local asked = {}
    ---@diagnostic disable-next-line: duplicate-set-field
    dialog.confirm = function(opts)
      asked[#asked + 1] = opts
      opts.on_answer(yes)
    end
    return asked
  end

  ---@param text string|nil
  local function type_name(text)
    ---@diagnostic disable-next-line: duplicate-set-field
    dialog.input = function(_, cb)
      cb(text)
    end
  end

  it("are bound in the mode they are for, in the terminals only", function()
    assert.same({}, own("n", "+"), "not in another buffer")
    terminal.open()
    for _, lhs in ipairs({ "+", "-", "?", "<C-+>" }) do
      assert.truthy(own("n", lhs).callback, lhs)
      assert.is_nil(own("t", lhs).callback, lhs .. " is typed into the shell")
    end
    for _, lhs in ipairs({ "<C-?>", "<C-S-/>", "<C-S-ß>" }) do
      assert.truthy(own("t", lhs).callback, lhs)
      assert.is_nil(own("n", lhs).callback, lhs)
    end
    assert.is_nil(own("t", "<BS>").callback, "Backspace stays the shell's")
  end)

  it("one with false gives a key back, one that moves leaves nothing behind", function()
    terminal.open()
    setup({ keymaps = { tab_help = false, tab_new = "<F5>" } })
    assert.is_nil(own("n", "?").callback)
    assert.is_nil(own("n", "+").callback)
    assert.truthy(own("n", "<F5>").callback)
    assert.equals(0, #notices, vim.inspect(notices))
  end)

  it("a global action keeps a key it has", function()
    setup({ keymaps = { cheatsheet = "?" } })
    terminal.open()
    assert.is_nil(own("n", "?").callback)
    assert.equals("tab_help", require("terminal.bindings.keymaps").taken()[1].action)
  end)

  it("a key the user gave to another action between terminals stays with that one", function()
    setup({
      keymaps = {
        next = "+",
        overview = { "<A-?>", "<C-?>" },
        ["goto"] = { "<A-%d>", "<C-%d>" },
        tab_close = "<C-4>",
      },
    })
    terminal.open()
    assert.truthy(own("n", "+").desc:lower():find("next", 1, true))
    assert.truthy(own("t", "<C-?>").desc:lower():find("overview", 1, true))
    assert.truthy(
      own("t", "<C-S-/>").desc:lower():find("cheatsheet", 1, true),
      "the other spellings stay"
    )
    assert.truthy(own("n", "<C-4>").desc:find("terminal 4", 1, true))
    local taken = {}
    for _, t in ipairs(require("terminal.bindings.keymaps").taken()) do
      taken[#taken + 1] = ("%s %s>%s"):format(t.lhs, t.action, t.by)
    end
    table.sort(taken)
    assert.same(
      { "+ tab_new>next", "<C-4> tab_close>goto", "<C-?> tab_help_insert>overview" },
      taken
    )
  end)

  it("a plain key the user moved wins over the default of another one", function()
    setup({ keymaps = { tab_new = "-" } })
    terminal.open()
    assert.truthy(own("n", "-").desc:lower():find("new terminal", 1, true))
    assert.is_nil(own("n", "+").callback)
    local taken = require("terminal.bindings.keymaps").taken()
    assert.equals(1, #taken)
    assert.same({ lhs = "-", by = "tab_new", action = "tab_close" }, taken[1])
    -- both set by the user: the first one of the list has it, and the other one is named
    setup({ keymaps = { tab_help = "<F6>", tab_new_named = "<F6>" } })
    assert.truthy(own("n", "<F6>").desc:lower():find("cheatsheet", 1, true))
    assert.equals("tab_new_named", require("terminal.bindings.keymaps").taken()[1].action)
    -- another mode is another key
    setup({ keymaps = { tab_help = "<F6>", tab_help_insert = "<F6>" } })
    assert.truthy(own("t", "<F6>").callback)
    assert.same({}, require("terminal.bindings.keymaps").taken())
  end)

  it("a map the user has in the buffer stays, whether it was there first or came later", function()
    local group = api.nvim_create_augroup("tab_keys_spec", {})
    api.nvim_create_autocmd("TermOpen", {
      group = group,
      callback = function(ev)
        vim.keymap.set("n", "?", "<Nop>", { buffer = ev.buf, desc = "my own" })
      end,
    })
    terminal.open()
    api.nvim_del_augroup_by_id(group)
    vim.keymap.set("n", "-", "<Nop>", { buffer = 0, desc = "my own" })
    setup()
    for _, lhs in ipairs({ "?", "-" }) do
      assert.equals("my own", vim.fn.maparg(lhs, "n", false, true).desc, lhs)
    end
    assert.truthy(own("n", "+").callback)
  end)

  it("+ starts a terminal in this window", function()
    terminal.open()
    local win = api.nvim_get_current_win()
    own("n", "+").callback()
    assert.equals("main,2", names())
    assert.equals(win, api.nvim_get_current_win())
  end)

  it("- asks, starts on No, and closes only after a yes", function()
    terminal.open()
    own("n", "+").callback()
    local asked = answer(false)
    own("n", "-").callback()
    assert.equals(1, #asked)
    assert.equals(2, asked[1].default)
    assert.truthy(asked[1].question:find("'2'", 1, true))
    assert.equals("main,2", names())
    answer(true)
    jobs.settle()
    own("n", "-").callback()
    assert.is_true(jobs.wait(function()
      return names() == "main"
    end))
  end)

  it("- means the terminal it was asked for, also when another one has its name by then", function()
    terminal.open()
    own("n", "+").callback()
    local later
    ---@diagnostic disable-next-line: duplicate-set-field
    dialog.confirm = function(opts)
      later = opts.on_answer
    end
    own("n", "-").callback()
    jobs.settle()
    terminal.close({ name = "2" })
    assert.is_true(jobs.wait(function()
      return names() == "main"
    end))
    terminal.new({ name = "2" })
    later(true)
    vim.wait(100)
    assert.equals("main,2", names())
    assert.equals(0, #notices, "it is gone, as was asked: " .. vim.inspect(notices))
  end)

  it("- closes one that has ended without a question", function()
    setup({ shell = jobs.exit_with(3), on_exit = "keep" })
    local h = terminal.open()
    assert.is_true(jobs.wait(function()
      return h.exited == true
    end))
    jobs.settle()
    local asked = answer(false)
    assert.is_true((terminal.close_here()))
    assert.equals(0, #asked)
    assert.is_true(jobs.wait(function()
      return names() == ""
    end))
  end)

  it("outside of a terminal there is nothing to close or to rename", function()
    assert.is_false((terminal.close_here()))
    assert.is_false((terminal.rename(nil, "x")))
    assert.is_true(said("in no terminal"))
  end)

  it("<C-+> asks for a name: blanks go, empty is a number, cancelled is none", function()
    terminal.open()
    type_name("  my build ")
    own("n", "<C-+>").callback()
    assert.equals("main,my build", names())
    type_name(nil)
    terminal.new_named()
    assert.equals("main,my build", names())
    type_name("   ")
    terminal.new_named()
    assert.equals("main,my build,3", names())
    type_name("my build")
    terminal.new_named()
    assert.equals("main,my build,3", names())
    assert.is_true(said("already"))
  end)

  it("rename keeps the number, the place and the job", function()
    terminal.open()
    local h = terminal.new()
    terminal.new()
    assert.is_true((terminal.rename({ name = "2" }, " server ")))
    assert.equals("main,server,3", names())
    assert.equals(2, h.number)
    assert.equals(-1, vim.fn.jobwait({ h.job }, 0)[1], "it keeps running")
    terminal.switch(2)
    assert.equals("server", terminal.name_here())
    -- the old name is free, the new one is found
    jobs.settle()
    assert.is_false((terminal.close({ name = "2" })))
    assert.is_true((terminal.close({ name = "server" })))
    assert.is_true(jobs.wait(function()
      return names() == "main,3"
    end))
  end)

  it("rename changes the title of a float", function()
    setup({ layout = "float", float = { title = true, border = "rounded" }, tabs = false })
    terminal.open({ name = "old" })
    assert.is_true((terminal.rename(nil, "fresh")))
    assert.truthy(vim.inspect(api.nvim_win_get_config(0).title):find("fresh", 1, true))
  end)

  it("rename refuses a name in use, the one of terminal 1, and an empty one", function()
    terminal.open()
    terminal.new()
    assert.is_false((terminal.rename({ name = "main" }, "x")))
    assert.is_false((terminal.rename({ name = "2" }, "main")))
    assert.is_false((terminal.rename({ name = "2" }, "  ")))
    assert.is_false((terminal.rename({ name = "9" }, "x")))
    ---@diagnostic disable-next-line: param-type-mismatch
    assert.is_false((terminal.rename("2", "x")), "a name is no target")
    terminal.new()
    assert.is_false((terminal.rename({ name = "2" }, "3")))
    assert.equals("main,2,3", names())
  end)

  it("rename refuses a name text still waits for, and only as long as it waits", function()
    terminal.open()
    local h = terminal.new()
    local state
    for i = 1, 60 do
      local name, value = debug.getupvalue(terminal.rename, i)
      if name == "state" then
        state = value
      end
    end
    -- (left behind by a delivery that is over: entries are not cleared)
    state.queued[require("terminal.core.registry").make_id(h.root, "logs")] = {}
    local queue = require("terminal.core.send_queue")
    local idle = queue.idle
    -- Test double: something is on its way; restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    queue.idle = function()
      return false
    end
    local while_waiting = terminal.rename(nil, "logs")
    queue.idle = idle
    assert.is_false(while_waiting)
    assert.is_true((terminal.rename(nil, "logs")))
  end)

  it("a number as a name is the number of the terminal", function()
    terminal.open()
    assert.equals(4, terminal.new({ name = "4" }).number)
    assert.equals("main,4", names())
    assert.is_true((terminal.rename({ name = "4" }, "logs")))
    assert.is_nil((terminal.new({ name = "4" })), "logs is number 4")
    assert.is_nil((terminal.new({ name = "1" })), "that is main")
    assert.is_false((terminal.rename({ name = "logs" }, "7")))
    assert.equals("main,logs", names())
    assert.is_true((terminal.rename({ name = "logs" }, "4")), "its own number")
    assert.equals("main,4", names())
    -- a number has four digits at most, as in the commands: a date is a name
    assert.equals(2, terminal.new({ name = "20261229" }).number)
    assert.is_true((terminal.rename({ name = "20261229" }, "20261230")))
  end)

  it(":Terminal new takes a name, :Terminal rename gives another one", function()
    setup({ commands = true })
    vim.cmd("Terminal open")
    vim.cmd("Terminal new web server")
    assert.equals("main,web server", names())
    vim.cmd("Terminal new")
    vim.cmd("Terminal rename logs")
    assert.equals("main,web server,logs", names())
    pcall(api.nvim_del_user_command, "Terminal")
  end)
end)
