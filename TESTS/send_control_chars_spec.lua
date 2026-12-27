---@diagnostic disable: undefined-field, redundant-parameter
-- TESTS/send_control_chars_spec.lua -- `:Terminal send` without `--exec` types, it never runs.

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe(":Terminal send with control characters in the buffer", function()
  local sent, warned, saved, buf

  before_each(function()
    sent, warned = {}, {}
    saved = { terminal = package.loaded["terminal"], notify = package.loaded["terminal.notify"] }
    package.loaded["terminal"] = {
      names = function()
        return {}
      end,
      send = function(text, opts)
        sent[#sent + 1] = { text = text, newline = opts.newline }
        return true
      end,
    }
    local function note(msg)
      warned[#warned + 1] = msg
    end
    package.loaded["terminal.notify"] = { warn = note, info = note, error = note }
    package.loaded["terminal.bindings.usrcmds"] = nil
    pcall(vim.api.nvim_del_user_command, "Terminal")
    require("terminal.bindings.usrcmds").setup()
    buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    pcall(vim.api.nvim_del_user_command, "Terminal")
    package.loaded["terminal"] = saved.terminal
    package.loaded["terminal.notify"] = saved.notify
    package.loaded["terminal.bindings.usrcmds"] = nil
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end)

  local function line(text)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
  end

  it("drops the CR a CRLF line ends in", function()
    line("rm -r build\r")
    vim.cmd("Terminal send line")
    assert.same({ { text = "rm -r build", newline = false } }, sent)
  end)

  it("presses Enter once for a CRLF line with --exec", function()
    line("make\r")
    vim.cmd("Terminal send line --exec")
    assert.same({ { text = "make", newline = true } }, sent)
  end)

  it("sends nothing for a CR, ^O or NUL inside the line without --exec", function()
    -- (`setline` stores a line feed as a NUL byte, which `get_lines` hands back as a line feed)
    for _, text in ipairs({ "echo a\recho b", "echo a\15", "echo a\necho b" }) do
      sent, warned = {}, {}
      vim.fn.setline(1, text)
      vim.cmd("Terminal send line")
      assert.same({}, sent)
      assert.equals(1, #warned)
    end
  end)

  it("still types a line with a Tab", function()
    line("\techo a")
    vim.cmd("Terminal send line")
    assert.same({ { text = "\techo a", newline = false } }, sent)
  end)
end)
