-- TESTS/isolate.lua -- a spec never reads or writes the data of the machine it runs on.
--
-- A child editor of testing.nvim gets an allowlist of the environment only, but its HOME is the real one, so the git a
-- spec starts reads the user's global config (signing key, global hooks). A run without that child editor inherits
-- everything: the variables that name data, git's pointers to a repository, and the real `stdpath()` folders.
-- TESTS/minimal_init.lua `dofile`s this once the dependencies are found and before any code of the plugin runs:
--   * what names data is unset (CI has none of it either);
--   * git has none of its pointers and reads no global and no system config (TESTS/isolate_git.lua);
--   * on Windows the home folder is an empty one;
--   * outside a child of testing.nvim (which has folders of its own) `stdpath()` points into a throwaway folder.
-- A spec that needs one of these sets it itself, to a folder of its own. TESTS/isolation_spec.lua proves it.

local UNSET = {
  "REPOS_DIR",
  "NVIM_CONFIG_DIR",
  "NVIM_CONFIG",
  "RULES_VAULT",
  "RULES_TRUST",
  "TASKS_VAULT",
  "TASKS_MARKER_DOCS",
  -- what testing.nvim carries on for a child that runs on the user's config
  "TESTING_OUTER_REPOS_DIR",
  "TESTING_OUTER_NVIM_CONFIG_DIR",
  "TESTING_OUTER_RULES_VAULT",
  "TESTING_OUTER_TASKS_VAULT",
}

local STATE = {
  XDG_CONFIG_HOME = "config",
  XDG_DATA_HOME = "data",
  XDG_STATE_HOME = "state",
  XDG_CACHE_HOME = "cache",
}

for _, name in ipairs(UNSET) do
  vim.env[name] = nil
end

local sandbox = vim.fs.normalize(vim.fn.tempname()) .. "-sandbox"
vim.fn.mkdir(sandbox, "p")

local here =
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
dofile(here .. "/isolate_git.lua")(sandbox)

-- Plugin and library code looks into `$HOME` by itself. On Windows, where the machines with such data are, the home
-- folder is an empty one (`$HOME` and `$USERPROFILE`, which must agree, in the native form). Not on other systems:
-- tools keep their installs below `$HOME`.
if vim.fn.has("win32") == 1 then
  vim.fn.mkdir(sandbox .. "/home", "p")
  -- the long form: the temp folder may be spelled short (`NAME~1`), and a `~` in the home folder reads as one more
  local home = (vim.uv.fs_realpath(sandbox .. "/home") or (sandbox .. "/home")):gsub("/", "\\")
  vim.env.HOME = home
  vim.env.USERPROFILE = home
end

-- A child of testing.nvim has `$TESTING_OUTER_XDG_STATE_HOME` (empty when the parent had none). Not `$TESTING_QUEUE`:
-- the in-process runner of testing.nvim switches it off too, and that editor has the folders of the machine.
if vim.fn.environ().TESTING_OUTER_XDG_STATE_HOME == nil then
  for name, folder in pairs(STATE) do
    vim.fn.mkdir(sandbox .. "/" .. folder, "p")
    vim.env[name] = sandbox .. "/" .. folder
  end
end
