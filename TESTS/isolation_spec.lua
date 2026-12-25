-- TESTS/isolation_spec.lua -- a spec never reads or writes the data of the machine (TESTS/isolate.lua). A child
-- editor whose environment points into a decoy folder loads what starts a spec (TESTS/minimal_init.lua) and works as
-- specs do (TESTS/isolation_probe.lua): nothing names the decoy any more, and its git stays in its own folder.
-- @cache-inputs TESTS/isolate.lua TESTS/isolate_git.lua TESTS/isolation_probe.lua TESTS/minimal_init.lua

local tests =
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))

---@param path string
---@param text string
local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local file = assert(io.open(path, "wb"))
  file:write(text)
  file:close()
end

---The environment of this process without what testing.nvim set for its child (a run without it has none of that),
---with every variable of a machine that names data bent into the decoy. The dependencies stay where this run has them.
---@param decoy string
---@return table<string, string>
local function machine(decoy)
  local env = vim.fn.environ()
  for name in pairs(env) do
    local up = name:upper()
    if
      up:sub(1, 14) == "TESTING_OUTER_"
      or up == "TESTING_QUEUE"
      or up:sub(1, 11) == "GIT_CONFIG_"
    then
      env[name] = nil
    end
  end
  -- every dependency this run loaded, by name: with stdpath and home bent, the search would not find an installed one
  for _, dir in ipairs(vim.api.nvim_list_runtime_paths()) do
    local repo = vim.fs.basename(dir)
    if repo:match("%.nvim$") then
      local var = (repo:upper():gsub("[^%w]", "_")) .. "_DIR"
      env[var] = env[var] or vim.fs.normalize(dir)
    end
  end
  local folders = {
    HOME = "home",
    USERPROFILE = "home",
    APPDATA = "home/roaming",
    LOCALAPPDATA = "home/local",
    XDG_CONFIG_HOME = "config",
    XDG_DATA_HOME = "data",
    XDG_STATE_HOME = "state",
    XDG_CACHE_HOME = "cache",
    REPOS_DIR = "repos",
    NVIM_CONFIG_DIR = "nvim-config",
    NVIM_CONFIG = "nvim-config",
    RULES_VAULT = "rules-vault",
    RULES_TRUST = "trust",
    TASKS_VAULT = "tasks-vault",
    TASKS_MARKER_DOCS = "marker.md",
    TESTING_OUTER_REPOS_DIR = "repos",
    TESTING_OUTER_NVIM_CONFIG_DIR = "nvim-config",
    TESTING_OUTER_RULES_VAULT = "rules-vault",
    TESTING_OUTER_TASKS_VAULT = "tasks-vault",
    GIT_CONFIG = "git-config",
    GIT_CONFIG_COUNT = "git-count",
    GIT_CONFIG_PARAMETERS = "git-parameters",
    GIT_COMMON_DIR = "git-common",
    GIT_OBJECT_DIRECTORY = "git-objects",
    GIT_NAMESPACE = "git-namespace",
  }
  for name, folder in pairs(folders) do
    env[name] = decoy .. "/" .. folder
  end
  env.GIT_CONFIG_GLOBAL = decoy .. "/global.gitconfig"
  env.GIT_CONFIG_SYSTEM = decoy .. "/system.gitconfig"
  -- as in a git hook
  env.GIT_DIR = decoy .. "/repo/.git"
  env.GIT_WORK_TREE = decoy .. "/repo"
  env.GIT_INDEX_FILE = decoy .. "/repo/.git/index"
  return env
end

---@diagnostic disable: undefined-global
-- luacheck: read globals describe it

local H = {
  ok = function(v, msg)
    assert(v, msg)
  end,
}

describe("TESTS/isolate.lua", function()
  it("keeps the data of the machine away from a spec @spawn", function()
    local decoy = vim.fs.normalize(vim.fn.tempname()) .. "-decoy"
    -- every place git takes a user's or a system's config from
    for _, file in ipairs({ "home/.gitconfig", "config/git/config", "global.gitconfig" }) do
      write(decoy .. "/" .. file, "[user]\n\tname = decoy-user\n")
    end
    write(decoy .. "/system.gitconfig", "[user]\n\temail = decoy@example.invalid\n")
    vim.fn.mkdir(decoy .. "/repo", "p")
    local result = vim.fn.tempname()
  -- stylua: ignore
  local argv = {
    vim.v.progpath, "-n", "-i", "NONE", "--headless", "-u", "NONE",
    "-l", tests .. "/isolation_probe.lua", decoy, result,
  }
    ---@param env table<string, string>
    local function probe(env, what)
      vim.fn.delete(result)
      local run = vim.system(argv, { env = env, clear_env = true, text = true }):wait(60000)
      H.ok(run.code == 0, what .. " ran: " .. (run.stderr or ""))
      return vim.json.decode(table.concat(vim.fn.readfile(result), "\n"))
    end

    local seen = probe(machine(decoy), "the probe")
    -- the in-process runner of testing.nvim: `$TESTING_QUEUE` is off there, the folders are the machine's
    local env = machine(decoy)
    env.TESTING_QUEUE = "off"
    local there = probe(env, "the in-process probe")
    local pointed = vim.uv.fs_stat(decoy .. "/repo/.git") ~= nil
    vim.fn.delete(decoy, "rf")
    vim.fn.delete(result)

    local function none(list, what)
      H.ok(#list == 0, what .. ": " .. vim.inspect(list))
    end
    none(seen.leaked, "variables that still name the data of the machine")
    if vim.fn.has("win32") == 1 then
      none(seen.homes, "home folders of the machine")
    end
    none(seen.stdpaths, "stdpath() folders of the machine")
    none(there.stdpaths, "stdpath() folders of the machine, in-process runner")
    H.ok(not pointed, "git wrote where $GIT_DIR points")
    H.ok(seen.init == "0:", "git init: " .. seen.init)
    H.ok(seen.mark == "0:", "git config: " .. seen.mark)
    H.ok(seen.read_back == "0:yes", "the fixture's own config: " .. seen.read_back)
    H.ok(
      seen.toplevel:lower() == ("0:" .. seen.folder):lower(),
      "the fixture's own folder: " .. seen.toplevel
    )
    H.ok(seen.git_user == "1:", "git reads the user's global config: " .. seen.git_user)
    H.ok(seen.git_email == "1:", "git reads the system config: " .. seen.git_email)
  end)
end)
