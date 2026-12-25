-- TESTS/sheet_git_spec.lua -- the git of a test sheet has nothing of the machine's git setup: a child editor with a
-- decoy home and a decoy `$GIT_DIR` loads what every sheet loads first (TESTS/sheets/_helpers.lua) and runs git.
-- @cache-inputs TESTS/isolate_git.lua TESTS/sheets/_helpers.lua

local root = vim.fs.dirname(
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
)

---@diagnostic disable: undefined-global
-- luacheck: read globals describe it

local H = {
  ok = function(v, msg)
    assert(v, msg)
  end,
}

describe("the git of a test sheet", function()
  it("has nothing of the machine's git setup @spawn", function()
    local decoy = vim.fs.normalize(vim.fn.tempname()) .. "-decoy"
    vim.fn.mkdir(decoy .. "/repo", "p")
    vim.fn.writefile({ "[user]", "  name = decoy-user" }, decoy .. "/.gitconfig")
    local result, script = vim.fn.tempname(), vim.fn.tempname() .. ".lua"
    vim.fn.writefile({
      "vim.fn.chdir(arg[1])",
      "dofile(arg[1] .. '/TESTS/sheets/_helpers.lua')",
      "local function git(...)",
      "  local res = vim.system({ 'git', ... }, { cwd = _G.DIR, text = true }):wait()",
      "  return res.code .. ':' .. vim.trim(res.stdout or '')",
      "end",
      "local out = { init = git('init', '-q'), user = git('config', '--get', 'user.name') }",
      "out.own = vim.uv.fs_stat(_G.DIR .. '/.git') ~= nil",
      "vim.fn.writefile({ vim.json.encode(out) }, arg[2])",
      "os.exit(0)",
    }, script)
    local env = vim.fn.environ()
    env.GIT_CONFIG_GLOBAL, env.GIT_CONFIG_NOSYSTEM = nil, nil
    env.HOME, env.USERPROFILE, env.XDG_CONFIG_HOME = decoy, decoy, decoy
    env.GIT_DIR = decoy .. "/repo/.git"
    local run = vim
      .system({
        vim.v.progpath,
        "-n",
        "-i",
        "NONE",
        "--headless",
        "-u",
        "NONE",
        "-l",
        script,
        root,
        result,
      }, { env = env, clear_env = true, text = true })
      :wait(60000)
    H.ok(run.code == 0, "the child ran: " .. (run.stderr or ""))
    local seen = vim.json.decode(vim.fn.readfile(result)[1])
    local pointed = vim.uv.fs_stat(decoy .. "/repo/.git") ~= nil
    vim.fn.delete(decoy, "rf")
    vim.fn.delete(result)
    vim.fn.delete(script)

    H.ok(not pointed, "git wrote where $GIT_DIR points")
    H.ok(seen.own, "the sheet's repository is in the sheet's own folder")
    H.ok(seen.init == "0:", "git init: " .. seen.init)
    H.ok(seen.user == "1:", "git reads the user's global config: " .. seen.user)
  end)
end)
