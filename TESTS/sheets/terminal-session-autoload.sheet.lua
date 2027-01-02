-- Neovim started in a project with the `autoload` of sessions.nvim (the real one): a terminal opened for a folder is back
-- in that folder, without a command of the user. With the folder deleted before the start it is in the project's
-- directory, and the warning can be read in `:messages`. `terminal.session-folder` does the same with :Session load.
local BOOT = [=[vim.opt.rtp:append(vim.g.terminal_sheets_sessions_nvim)
vim.cmd.cd(vim.fn.fnameescape(vim.fn.stdpath("data") .. "/proj"))
require("sessions").setup({ root = vim.fn.stdpath("data") .. "/sessions", autosave = false, save_last = false, autoload = true })
require("terminal").setup({ shell = vim.fn.has("win32") == 1 and { "cmd.exe" } or { "sh" } })]=]
return {
  id = "terminal.session-autoload",
  feature = "terminal.sessions",
  title = "terminal.nvim: started in the project with autoload, a folder's terminal is back, or the warning is in :messages",
  task = "terminal.nvim/live-check",
  requires = {
    {
      lua = [[vim.g.terminal_sheets_sessions_nvim ~= nil]],
      reason = "sessions.nvim was not found (TESTS/minimal_init.lua, vim.g.terminal_sheets_sessions_nvim)",
    },
  },
  steps = {
    {
      -- below stdpath("data"): the temp folder of an editor goes when it quits
      lua = [[local proj = vim.fn.stdpath("data") .. "/proj"
      vim.fn.mkdir(proj .. "/.git", "p")
      vim.fn.mkdir(proj .. "/docs", "p")
      vim.fn.writefile({ "notes" }, proj .. "/notes.txt")
      vim.fn.writefile(vim.split([=[]] .. BOOT .. [[]=], "\n"), vim.fn.stdpath("data") .. "/boot.lua")
      dofile(vim.fn.stdpath("data") .. "/boot.lua")
      vim.cmd.edit("notes.txt")]],
      note = "a project with docs/; the configuration of the editor is in a file, for the starts to come",
    },
    { keys = ":Terminal open --dir=docs --layout=split<CR>", note = "a terminal for docs/" },
    { wait = [[#require("terminal").list() == 1]], timeout = 8000 },
    { input = "<C-\\><C-n>:Terminal hide docs/<CR>" },
    { wait = [[vim.bo.buftype == ""]] },
    { keys = ":Session save<CR>" },
    { wait = [[#vim.fn.glob(vim.fn.stdpath("data") .. "/sessions/.*.terminals.json", true, true) == 1]], timeout = 8000 },

    {
      restart = true,
      args = { "-c", "lua dofile(vim.fn.stdpath('data') .. '/boot.lua')" },
      note = "a new start in the project",
    },
    { wait = [[#require("terminal").list() == 1]], timeout = 8000, note = "the terminal is there by itself" },
    {
      lua = [[_G.cwd_is = function(dir)
        local h = require("terminal").list()[1]
        return h.name == "docs/" and vim.uv.fs_realpath(h.cwd) == vim.uv.fs_realpath(vim.fn.stdpath("data") .. "/" .. dir)
      end]],
    },
    { expect = [[_G.cwd_is("proj/docs")]], note = "under its name, in docs/" },
    { expect = [[vim.fn.bufwinid(require("terminal").list()[1].bufnr) == -1]], note = "hidden, as it was" },
    { keys = ":Terminal toggle docs/<CR>" },
    { wait = [[vim.fn.bufwinid(require("terminal").list()[1].bufnr) ~= -1]], note = "toggle shows it" },

    { lua = [[vim.fn.delete(vim.fn.stdpath("data") .. "/proj/docs", "rf")]], note = "the folder is deleted" },
    { restart = true, args = { "-c", "lua dofile(vim.fn.stdpath('data') .. '/boot.lua')" }, note = "and a new start" },
    { wait = [[#require("terminal").list() == 1]], timeout = 8000 },
    {
      lua = [[_G.cwd_is = function(dir)
        local h = require("terminal").list()[1]
        return h.name == "docs/" and vim.uv.fs_realpath(h.cwd) == vim.uv.fs_realpath(vim.fn.stdpath("data") .. "/" .. dir)
      end]],
    },
    { expect = [[_G.cwd_is("proj")]], note = "under its name, in the project" },
    {
      wait = [[vim.fn.execute("messages"):gsub("%s+", " "):find("reopened in the project's directory", 1, true) ~= nil]],
      timeout = 5000,
      note = "the warning is in :messages",
    },
  },
}
