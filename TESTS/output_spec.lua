---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/output_spec.lua -- terminal.output: what a terminal printed, opened in the reading copy (:Log view).

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/]") or ".") .. "/support/env.lua").isolate()

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)[/]") or "."
local jobs = dofile(here .. "/support/jobs.lua")

--- A short real command that prints `word` and ends.
---@param word string
---@return string[]
local function echo(word)
  if vim.fn.has("win32") == 1 then
    return { "cmd", "/c", "echo", word }
  end
  return { "sh", "-c", "echo " .. word }
end

--- Run `word` echoed as the job of terminal `name`, and wait until it ended and its buffer shows the word.
--- Windows: a headless Neovim gets no ConPTY output into a terminal buffer (the program writes to the editor's own
--- stdout, measured 2026-12-19), so there the buffer is filled by hand after a real short job ended; the real
--- output path is covered by the Linux and WSL runs.
---@param terminal table
---@param word string
---@param name string
local function run_echo(terminal, word, name)
  local code
  local windows = vim.fn.has("win32") == 1
  local _, _, handle = terminal.run(windows and jobs.exit_with(0) or echo(word), {
    direct = true,
    name = name,
    focus = false,
    on_exit = function(c)
      code = c
    end,
  })
  assert.is_true(jobs.wait(function()
    return code ~= nil and (windows or jobs.shows(handle.bufnr, word))
  end))
  if windows then
    vim.bo[handle.bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(handle.bufnr, 0, -1, false, { word })
  end
end

describe("terminal.output", function()
  local terminal
  local original_notify = vim.notify
  local viewed

  before_each(function()
    for _, mod in ipairs({
      "terminal",
      "terminal.config",
      "terminal.backends.native",
      "terminal.bindings",
    }) do
      package.loaded[mod] = nil
    end
    -- Test double: nothing here is meant to reach the user; restored in after_each.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function() end

    terminal = require("terminal")
    terminal.setup({
      shell = jobs.sleeper(),
      start_insert = false,
      commands = false,
      keymaps = { preset = false },
    })
    viewed = nil
    pcall(vim.api.nvim_del_user_command, "Log")
  end)

  after_each(function()
    pcall(vim.api.nvim_del_user_command, "Log")
    vim.notify = original_notify
    pcall(terminal.teardown)
  end)

  local function stub_log()
    -- Test double for casedesk.nvim's `:Log view <file>`: records the file and what it holds.
    vim.api.nvim_create_user_command("Log", function(o)
      local file = o.args:match("^view%s+(.+)$")
      viewed = { file = file, lines = vim.fn.readfile(file) }
    end, { nargs = "+" })
  end

  it("opens what a command printed after it ended", function()
    stub_log()
    run_echo(terminal, "hello-output", "job")
    local path, err = terminal.output({ name = "job" })
    assert.is_nil(err)
    assert.is_truthy(path)
    assert.equals(path, viewed.file)
    assert.is_truthy(table.concat(viewed.lines, "\n"):find("hello-output", 1, true))
  end)

  it("hands the name of the file over as one word, whatever the temp folder is called", function()
    local NAME = "TERMINAL_NVIM_OUTPUT_SPEC"
    local mark = "let terminal_output_spec = 1" -- a global variable; without `g:`, as Windows takes no `:` in a name
    local names = { "a b", "$" .. NAME, "+" .. mark, "50%", "a#b", "a'b" }
    if vim.fn.has("win32") == 0 then
      vim.list_extend(names, { "a\n" .. mark, "a|" .. mark, "`=(`" })
    end
    local handed
    vim.api.nvim_create_user_command("Log", function(o)
      handed = o.fargs
    end, { nargs = "+" })
    local bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "x" })
    -- the facade as `run` sees it, with a terminal that is only a buffer
    local host = {
      resolve = function()
        return "job", nil, "root"
      end,
      fail = function() end,
      state = {
        registry = {
          find = function()
            return { bufnr = bufnr, backend = "native" }
          end,
        },
      },
    }
    local base, tempname = vim.fn.tempname(), vim.fn.tempname
    vim.env[NAME] = "val"
    local bad = {}
    for _, name in ipairs(names) do
      local dir = base .. "/" .. name
      vim.fn.mkdir(dir, "p")
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.fn.tempname = function()
        return dir .. "/0"
      end
      handed = nil
      local ok, path, err = pcall(require("terminal.output").run, host)
      if not ok or path ~= dir .. "/0.log" or not vim.deep_equal(handed, { "view", path }) then
        bad[#bad + 1] = ("%s: %s, handed %s"):format(
          vim.inspect(name),
          tostring(err or path),
          vim.inspect(handed)
        )
      end
    end
    vim.fn.tempname = tempname
    vim.api.nvim_buf_delete(bufnr, { force = true })
    vim.env[NAME] = nil
    vim.fn.delete(base, "rf")
    assert.same({}, bad)
    assert.is_nil(vim.g.terminal_output_spec)
  end)

  it("says so without :Log (casedesk.nvim) and writes nothing", function()
    run_echo(terminal, "x", "job")
    local path, err = terminal.output({ name = "job" })
    assert.is_nil(path)
    assert.is_truthy(err:find("casedesk", 1, true))
  end)

  it("reports an unknown terminal", function()
    stub_log()
    local path, err = terminal.output({ name = "nope" })
    assert.is_nil(path)
    assert.is_truthy(err:find("no terminal 'nope'", 1, true))
    assert.is_nil(viewed)
  end)

  it("cleans control characters and trailing blank lines", function()
    local out = require("terminal.output").clean({ "a\27[0mb", "tab\there", "", "" })
    assert.same({ "a[0mb", "tab\there" }, out)
  end)

  it("is a :Terminal output route", function()
    stub_log()
    terminal.setup({ shell = jobs.sleeper(), start_insert = false, keymaps = { preset = false } })
    run_echo(terminal, "via-cmd", "main")
    vim.cmd("Terminal output main")
    assert.is_truthy(viewed)
    assert.is_truthy(table.concat(viewed.lines, "\n"):find("via-cmd", 1, true))
  end)
end)
