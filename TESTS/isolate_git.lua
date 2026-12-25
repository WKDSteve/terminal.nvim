-- TESTS/isolate_git.lua -- the git of a spec or a test sheet has nothing of the machine's git setup. Returns a function
-- that changes the environment of this editor, so it holds for every process started from it:
--   * git's pointers are unset: a run from a git hook has `$GIT_DIR`, and a fixture's commit or `git config` would go
--     to the real repository;
--   * no global config (signing key, global hooks, aliases) and no system config: the global one is an empty file.
--     A fixture names its user itself.

local POINTERS = {
  "GIT_DIR",
  "GIT_WORK_TREE",
  "GIT_INDEX_FILE",
  "GIT_COMMON_DIR",
  "GIT_OBJECT_DIRECTORY",
  "GIT_NAMESPACE",
  "GIT_CONFIG",
  "GIT_CONFIG_SYSTEM",
  "GIT_CONFIG_COUNT",
  "GIT_CONFIG_PARAMETERS",
}

---@param folder string  an existing throwaway folder for the empty global config
return function(folder)
  for _, name in ipairs(POINTERS) do
    vim.env[name] = nil
  end
  local file = folder .. "/gitconfig"
  assert(io.open(file, "w")):close()
  vim.env.GIT_CONFIG_GLOBAL = file
  vim.env.GIT_CONFIG_NOSYSTEM = "1"
end
