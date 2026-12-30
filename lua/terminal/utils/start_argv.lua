---@module 'terminal.utils.start_argv'
--- The argv to start a program with. Windows looks for a bare name in the current folder, and in the folder the
--- program is to run in, before $PATH: a `gh.exe` or `wezterm.exe` in the repository that is open would be started in
--- place of the installed one. `lib.nvim.cross.executable.argv` puts the full path of the program on $PATH there; with
--- an older lib.nvim the argv is unchanged.
---
--- Messages keep naming `argv[1]` (the short name), not the resolved path: this only changes what is started.

---@param argv string[]
---@return string[]
return function(argv)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.argv) == "function" then
    return executable.argv(argv)
  end
  return argv
end
