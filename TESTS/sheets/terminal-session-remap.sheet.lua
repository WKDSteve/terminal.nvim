-- The real sessions.nvim with absolute paths (`relative_paths` off) and a `root_remap`: a session with a terminal for
-- a folder of the project is stored with the absolute directory; loaded on "another machine" -- the project at
-- another path, named in `root_remap` -- the terminal comes back in that folder of the new place.
-- `terminal.session-moved` checks the same move with `relative_paths` (`{{SESSION_ROOT}}`). A terminal for a folder
-- outside the project is no part of the session at all (it belongs to another project): `terminal.sessions` says so
-- when it loads one.
return {
  id = "terminal.session-remap",
  feature = "terminal.sessions",
  title = "terminal.nvim: a session's terminal follows a root_remap to the project's new path",
  task = "terminal.nvim/abnahme-session-terminals-nach-umzug-auf-anderen-rechner",
  requires = {
    {
      lua = [[vim.g.terminal_sheets_sessions_nvim ~= nil]],
      reason = "sessions.nvim was not found (TESTS/minimal_init.lua, vim.g.terminal_sheets_sessions_nvim)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.opt.rtp:append(vim.g.terminal_sheets_sessions_nvim)
      -- real paths: a session stores the directory as the system names it (macOS's temp directory is a symlink), so
      -- the key of a root_remap has to be spelled that way too
      local base = vim.fs.normalize(vim.uv.fs_realpath(_G.DIR))
      _G.OLD = base .. "/old"
      _G.NEW = base .. "/new"
      for _, p in ipairs({ _G.OLD, _G.NEW }) do
        vim.fn.mkdir(p .. "/.git", "p")
        vim.fn.mkdir(p .. "/docs", "p")
      end
      _G.sessions_opts = { root = _G.DIR .. "/sessions", relative_paths = false, autosave = false, autoload = false, save_last = false }
      require("sessions").setup(_G.sessions_opts)
      _G.setup()
      ---The live terminal whose directory is `dir` (real paths: macOS's temp directory is a symlink).
      _G.term_in = function(dir)
        local want = vim.uv.fs_realpath(dir)
        for _, h in ipairs(require("terminal").list()) do
          if not h.exited and h.cwd and vim.uv.fs_realpath(h.cwd) == want then
            return h
          end
        end
      end
      vim.cmd.cd(vim.fn.fnameescape(_G.OLD))
      vim.cmd.edit("notes.txt")]],
      note = "a project with a docs/ folder, sessions.nvim with absolute paths",
    },
    {
      keys = ":Terminal open --dir=docs --layout=split<CR>",
      note = "a terminal in a folder of the project",
    },
    { wait = [[_G.term_in(_G.OLD .. "/docs") ~= nil]], timeout = 8000 },
    { keys = ":Session save work<CR>", note = "save the session" },
    {
      wait = [[(function()
        local f = io.open(_G.DIR .. "/sessions/.work.terminals.json")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        local ok, decoded = pcall(vim.json.decode, text)
        if not ok or type(decoded) ~= "table" or not decoded.terminals[1] then return false end
        return vim.uv.fs_realpath(decoded.terminals[1].cwd) == vim.uv.fs_realpath(_G.OLD .. "/docs")
          and not text:find("SESSION_ROOT", 1, true)
      end)()]],
      note = "the sidecar holds the directory absolute, no {{SESSION_ROOT}}",
    },
    {
      lua = [[for _, h in ipairs(require("terminal").list()) do
        require("terminal").close({ name = h.name })
      end
      vim.cmd.cd(vim.fn.fnameescape(_G.NEW))
      local opts = vim.deepcopy(_G.sessions_opts)
      opts.root_remap = { [_G.OLD] = _G.NEW }
      require("sessions.config").setup(opts)]],
      note = "the terminals closed; the project at another path, root_remap names old -> new",
    },
    { wait = [[_G.names() == ""]] },
    { keys = ":Session load work<CR>", note = "load it at the new place" },
    {
      wait = [[_G.term_in(_G.NEW .. "/docs") ~= nil]],
      timeout = 8000,
      note = "the terminal is in docs/ of the new project path",
    },
    {
      expect = [[_G.term_in(_G.OLD .. "/docs") == nil and not _G.noted("reopened in the project's directory")]],
      note = "not at the old place, and not moved to the project root",
    },
  },
  manual = {
    "On a second machine with another path (and another OS): :Session load brings the folder terminal back, the command of a run terminal starts there after its question",
  },
}
