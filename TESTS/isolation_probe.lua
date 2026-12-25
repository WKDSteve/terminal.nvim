-- TESTS/isolation_probe.lua -- the child editor of TESTS/isolation_spec.lua. Its environment points into a decoy
-- folder, as the environment of a machine points at its real data.
--
--   nvim -n -i NONE --headless -u NONE -l TESTS/isolation_probe.lua <decoy> <result file>
--
-- It loads what starts a spec, then writes down what still names the decoy and what its git does.

local decoy, result = vim.fs.normalize(arg[1]), arg[2]
local tests =
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
local needle = decoy:lower()

---@param value any
---@return boolean
local function in_decoy(value)
  return type(value) == "string" and value:gsub("\\", "/"):lower():find(needle, 1, true) ~= nil
end

dofile(tests .. "/minimal_init.lua")

-- reported apart (the home folders) or left alone on purpose (testing.nvim does not redirect them either)
local HOMES = {
  HOME = true,
  USERPROFILE = true,
  APPDATA = true,
  LOCALAPPDATA = true,
  HOMEDRIVE = true,
  HOMEPATH = true,
}

local out = { leaked = {}, stdpaths = {}, homes = {} }
for name, value in pairs(vim.fn.environ()) do
  if not HOMES[name:upper()] and in_decoy(value) then
    out.leaked[#out.leaked + 1] = name
  end
end
table.sort(out.leaked)
for _, name in ipairs({ "HOME", "USERPROFILE" }) do
  if in_decoy(vim.env[name]) then
    out.homes[#out.homes + 1] = name
  end
end
for _, what in ipairs({ "config", "data", "state", "cache" }) do
  if in_decoy(vim.fn.stdpath(what)) then
    out.stdpaths[#out.stdpaths + 1] = what
  end
end

local folder = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(folder, "p")
folder = vim.fs.normalize(assert(vim.uv.fs_realpath(folder)))

---@param ... string
---@return string  "<exit code>:<stdout>"
local function git(...)
  local res = vim.system({ "git", ... }, { cwd = folder, text = true }):wait()
  return res.code .. ":" .. vim.trim(res.stdout or "")
end

-- a fixture's repository: made and written in the folder it was given, not where a pointer of git says
out.init = git("init", "-q")
out.mark = git("config", "probe.mark", "yes")
out.read_back = git("config", "--get", "probe.mark")
out.toplevel = git("rev-parse", "--show-toplevel")
out.folder = folder

-- the config files of the user and the system, offered again: the home folders point at the decoy once more, and so
-- does the system file
vim.env.HOME, vim.env.USERPROFILE, vim.env.XDG_CONFIG_HOME =
  decoy .. "/home", decoy .. "/home", decoy .. "/config"
vim.env.GIT_CONFIG_SYSTEM = decoy .. "/system.gitconfig"
out.git_user = git("config", "--get", "user.name")
out.git_email = git("config", "--get", "user.email")

local file = assert(io.open(result, "wb"))
file:write(vim.json.encode(out))
file:close()
os.exit(0)
