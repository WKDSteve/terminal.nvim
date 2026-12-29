---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- TESTS/repos_spec.lua -- the repository status area: the rules (terminal.repos.classify), the
-- data layer with a fake git/gh (terminal.repos) and the panel (terminal.repos.panel).

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local classify = require("terminal.repos.classify")
local repos = require("terminal.repos")
local panel = require("terminal.repos.panel")

describe("terminal.repos.classify.local_state", function()
  it("a clean branch in sync is clean", function()
    local l = classify.local_state("## main...origin/main\n")
    assert.equals("clean", l.state)
    assert.equals("main", l.branch)
    assert.equals("origin/main", l.upstream)
    assert.equals("clean", classify.local_text(l))
  end)

  it("changed files (staged, unstaged, untracked) make it dirty", function()
    local l = classify.local_state("## main...origin/main\n M a.lua\nA  b.lua\n?? c.lua\n")
    assert.equals("dirty", l.state)
    assert.equals(3, l.changed)
    assert.equals("3 changed", classify.local_text(l))
  end)

  it("commits not pushed are unpushed, not dirty", function()
    local l = classify.local_state("## main...origin/main [ahead 2]\n")
    assert.equals("unpushed", l.state)
    assert.equals(2, l.ahead)
    assert.equals("ahead 2", classify.local_text(l))
  end)

  it("behind and diverged", function()
    assert.equals("behind", classify.local_state("## main...origin/main [behind 3]\n").state)
    local d = classify.local_state("## main...origin/main [ahead 1, behind 4]\n")
    assert.equals("diverged", d.state)
    assert.equals("ahead 1, behind 4", classify.local_text(d))
  end)

  it("dirty and ahead are both named", function()
    local l = classify.local_state("## main...origin/main [ahead 1]\n M a\n")
    assert.equals("dirty", l.state)
    assert.equals("1 changed, ahead 1", classify.local_text(l))
  end)

  it("a branch without upstream and a gone upstream", function()
    local l = classify.local_state("## topic\n")
    assert.equals("topic", l.branch)
    assert.is_nil(l.upstream)
    assert.is_true(classify.local_state("## topic...origin/topic [gone]\n").gone)
  end)

  it("a new repository without commits", function()
    assert.equals("main", classify.local_state("## No commits yet on main\n").branch)
  end)
end)

describe("terminal.repos.classify CI", function()
  local function job(conclusion, ...)
    local steps = {}
    for _, name in ipairs({ ... }) do
      steps[#steps + 1] = { name = name, conclusion = "failure" }
    end
    return { conclusion = conclusion, steps = steps }
  end

  it("maps status and conclusion", function()
    assert.equals("green", classify.run_state({ status = "completed", conclusion = "success" }))
    assert.equals("running", classify.run_state({ status = "in_progress" }))
    assert.equals("queued", classify.run_state({ status = "queued" }))
    assert.equals("queued", classify.run_state({ status = "waiting" }))
    assert.equals(
      "cancelled",
      classify.run_state({ status = "completed", conclusion = "cancelled" })
    )
    assert.equals("skipped", classify.run_state({ status = "completed", conclusion = "skipped" }))
    assert.equals("none", classify.run_state({}))
  end)

  it("a failed run without job data is red", function()
    assert.equals("red", classify.run_state({ status = "completed", conclusion = "failure" }))
  end)

  it("a run whose every failed job failed in the setup step is waiting for approval", function()
    local run = {
      status = "completed",
      conclusion = "failure",
      jobs = { job("failure", "Set up runner"), job("failure", "Set up runner") },
    }
    assert.equals("approval", classify.run_state(run))
  end)

  it("one job failing in a step of the workflow makes it red", function()
    local run = {
      status = "completed",
      conclusion = "failure",
      jobs = { job("failure", "Set up runner"), job("failure", "Run cargo test") },
    }
    assert.equals("red", classify.run_state(run))
  end)

  it("a failed job without a failed step is not a refusal", function()
    local run = { status = "completed", conclusion = "failure", jobs = { job("failure") } }
    assert.equals("red", classify.run_state(run))
  end)

  it("the state of a commit is the worst of its runs", function()
    local green = { status = "completed", conclusion = "success" }
    local red = { status = "completed", conclusion = "failure" }
    local running = { status = "in_progress" }
    assert.equals("red", classify.ci_state({ green, red, running }))
    assert.equals("running", classify.ci_state({ green, running }))
    assert.equals("green", classify.ci_state({ green, green }))
    assert.equals("none", classify.ci_state({}))
  end)

  it("names the approval command after the repository", function()
    assert.equals("testing ci trust o/streamtap def", classify.trust_command("o/streamtap", "def"))
    assert.equals(
      "o/streamtap",
      classify.owner_repo_of("https://github.com/o/streamtap/actions/runs/9")
    )
    assert.is_nil(classify.owner_repo_of("https://example.com/o/r/actions/runs/9"))
    assert.is_nil(classify.trust_command("streamtap", "def"), "a bare name is not owner/repo")
    assert.is_nil(classify.trust_command("o/r", "xyz"), "not a hex sha")
  end)

  it("offers no command for a directory name a shell would read as more than a word", function()
    for _, bad in ipairs({ "a b", "x;rm -rf ~", "$(id)", "a`b`", "a&b", "", "a\nb" }) do
      -- the sha left out on purpose: the name alone already refuses
      ---@diagnostic disable-next-line: missing-parameter
      assert.is_nil(classify.trust_command(bad), bad)
    end
  end)
end)

--- A fake `git`/`gh`: `script[key]` is `{ code, stdout, stderr }`, key = the command joined by blanks.
---@param script table<string, table>
---@return Terminal.RepoExec exec
---@return string[] calls
local function fake(script)
  local calls = {}
  local function exec(cmd, cwd, on_done)
    local key = table.concat(cmd, " ")
    calls[#calls + 1] = cwd .. ": " .. key
    local r = script[key] or { 1, "", "unexpected: " .. key }
    on_done(r[1], r[2] or "", r[3] or "")
  end
  return exec, calls
end

local LIST =
  "gh run list --event push --limit 10 --json databaseId,status,conclusion,name,headSha,url"
local STATUS = "git status --porcelain=v1 -b"

local function collect(roots, opts)
  local got
  repos.collect(roots, opts, function(rows)
    got = rows
  end)
  return got
end

describe("terminal.repos", function()
  before_each(function()
    repos.reset()
  end)

  it("roots_of lists each root once, in order, and skips handles without one", function()
    local roots =
      repos.roots_of({ { root = "/a" }, {}, { root = "/b" }, { root = "/a" }, { root = "" } })
    assert.same({ "/a", "/b" }, roots)
  end)

  it("reads the local and the CI state of a repository", function()
    local exec = fake({
      [STATUS] = { 0, "## main...origin/main [ahead 1]\n" },
      [LIST] = {
        0,
        vim.json.encode({
          {
            databaseId = 7,
            status = "completed",
            conclusion = "success",
            name = "ci",
            headSha = "abc",
            url = "u1",
          },
        }),
      },
    })
    local rows = collect({ "/r/streamtap" }, { exec = exec, has_gh = true })
    assert.equals(1, #rows)
    assert.equals("streamtap", rows[1].name)
    assert.equals("unpushed", rows[1].local_state.state)
    assert.equals("green", rows[1].ci)
    assert.equals("u1", rows[1].run_url)
    assert.matches("streamtap", repos.format(rows[1]))
    assert.matches("ahead 1", repos.format(rows[1]))
    assert.matches("CI: green", repos.format(rows[1]))
  end)

  it("tells a refusal of the runner guard from a real failure and names the command", function()
    local runs = vim.json.encode({
      {
        databaseId = 9,
        status = "completed",
        conclusion = "failure",
        name = "ci",
        headSha = "def",
        url = "https://github.com/o/streamtap/actions/runs/9",
      },
      {
        databaseId = 8,
        status = "completed",
        conclusion = "success",
        name = "ci",
        headSha = "old",
        url = "u8",
      },
    })
    local refused = vim.json.encode({
      jobs = {
        { conclusion = "failure", steps = { { name = "Set up runner", conclusion = "failure" } } },
        { conclusion = "failure", steps = { { name = "Set up runner", conclusion = "failure" } } },
      },
    })
    local exec = fake({
      [STATUS] = { 0, "## main...origin/main\n" },
      [LIST] = { 0, runs },
      ["gh run view 9 --json jobs"] = { 0, refused },
    })
    local rows = collect({ "/r/streamtap" }, { exec = exec, has_gh = true })
    assert.equals("approval", rows[1].ci)
    assert.equals("testing ci trust o/streamtap def", rows[1].trust)
    assert.matches("waiting for approval", repos.format(rows[1]))
    assert.matches("testing ci trust o/streamtap def", repos.format(rows[1]))

    repos.reset()
    local genuine = vim.json.encode({
      jobs = {
        { conclusion = "failure", steps = { { name = "Run cargo test", conclusion = "failure" } } },
      },
    })
    exec = fake({
      [STATUS] = { 0, "## main...origin/main\n" },
      [LIST] = { 0, runs },
      ["gh run view 9 --json jobs"] = { 0, genuine },
    })
    rows = collect({ "/r/streamtap" }, { exec = exec, has_gh = true })
    assert.equals("red", rows[1].ci)
    assert.is_nil(rows[1].trust)
  end)

  it(
    "two runs refused by the guard are waiting for approval; one genuine failure is red",
    function()
      local function run(id, name)
        return {
          databaseId = id,
          status = "completed",
          conclusion = "failure",
          name = name,
          headSha = "d",
          url = "https://github.com/o/streamtap/actions/runs/" .. id,
        }
      end
      local runs = vim.json.encode({ run(2, "ci"), run(1, "lint") })
      local refused = vim.json.encode({
        jobs = {
          {
            conclusion = "failure",
            steps = { { name = "Set up runner", conclusion = "failure" } },
          },
        },
      })
      local genuine = vim.json.encode({
        jobs = {
          { conclusion = "failure", steps = { { name = "Run tests", conclusion = "failure" } } },
        },
      })
      local exec = fake({
        [STATUS] = { 0, "## main\n" },
        [LIST] = { 0, runs },
        ["gh run view 2 --json jobs"] = { 0, refused },
        ["gh run view 1 --json jobs"] = { 0, refused },
      })
      local rows = collect({ "/r/streamtap" }, { exec = exec, has_gh = true })
      assert.equals("approval", rows[1].ci)
      assert.equals("testing ci trust o/streamtap d", rows[1].trust)

      repos.reset()
      exec = fake({
        [STATUS] = { 0, "## main\n" },
        [LIST] = { 0, runs },
        ["gh run view 2 --json jobs"] = { 0, refused },
        ["gh run view 1 --json jobs"] = { 0, genuine },
      })
      rows = collect({ "/r/streamtap" }, { exec = exec, has_gh = true })
      assert.equals("red", rows[1].ci)
      assert.is_nil(rows[1].trust)
      assert.equals("https://github.com/o/streamtap/actions/runs/1", rows[1].run_url)
    end
  )

  it("only the runs of the newest commit count", function()
    local exec = fake({
      [STATUS] = { 0, "## main\n" },
      [LIST] = {
        0,
        vim.json.encode({
          {
            databaseId = 3,
            status = "completed",
            conclusion = "success",
            name = "ci",
            headSha = "new",
          },
          {
            databaseId = 2,
            status = "completed",
            conclusion = "failure",
            name = "ci",
            headSha = "old",
          },
        }),
      },
    })
    assert.equals("green", collect({ "/r/x" }, { exec = exec, has_gh = true })[1].ci)
  end)

  it(
    "a repository without a run has none, a missing gh or a failing gh is a message, not an error",
    function()
      local exec = fake({ [STATUS] = { 0, "## main\n" }, [LIST] = { 0, "[]" } })
      assert.equals("none", collect({ "/r/a" }, { exec = exec, has_gh = true })[1].ci)

      repos.reset()
      local rows = collect({ "/r/a" }, { exec = exec, has_gh = false })
      assert.equals("unavailable", rows[1].ci)
      assert.matches("gh is not installed", repos.format(rows[1]))

      repos.reset()
      exec = fake({
        [STATUS] = { 0, "## main\n" },
        [LIST] = { 4, "", "error connecting to api.github.com\nsecond line" },
      })
      rows = collect({ "/r/a" }, { exec = exec, has_gh = true })
      assert.equals("unavailable", rows[1].ci)
      assert.equals("error connecting to api.github.com", rows[1].ci_error)
      assert.matches("n/a %(error connecting", repos.format(rows[1]))
    end
  )

  it("a directory that is not a repository shows the git message", function()
    local exec = fake({
      [STATUS] = { 128, "", "fatal: not a git repository (or any of the parent directories): .git" },
      [LIST] = { 1, "", "no git remotes found" },
    })
    local rows = collect({ "/r/none" }, { exec = exec, has_gh = true })
    assert.is_nil(rows[1].local_state)
    assert.matches("not a git repository", repos.format(rows[1]))
  end)

  -- Signals exist on POSIX only; the case is not registered elsewhere.
  if vim.fn.has("win32") == 0 and vim.fn.executable("sh") == 1 then
    it("a git that a signal ended is a failure, not a clean repository", function()
      local git = fake({ [LIST] = { 0, "[]" } })
      local function exec(cmd, cwd, on_done)
        if cmd[1] ~= "git" then
          return git(cmd, cwd, on_done)
        end
        -- The branch line is out, the changed files are not: half of `git status`.
        local half = "echo '## main...origin/main'; kill -9 $$"
        repos.default_exec({ "sh", "-c", half }, vim.fn.getcwd(), on_done)
      end
      local rows
      repos.collect({ "/r/killed" }, { exec = exec, has_gh = true }, function(r)
        rows = r
      end)
      vim.wait(5000, function()
        return rows ~= nil
      end, 10)
      assert.is_nil(rows[1].local_state)
      assert.equals("git failed (exit 137)", rows[1].local_error) -- 128 + SIGKILL
    end)
  end

  it("asks git without taking the index lock of a repository in use @spawn", function()
    if vim.fn.executable("git") ~= 1 then
      print("n/a  git is not on $PATH")
      return
    end
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local function git(...)
      local res = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
      assert.equals(0, res.code, res.stderr)
    end
    git("init", "-q")
    vim.fn.writefile({ "one" }, dir .. "/file.txt")
    git("add", "file.txt")
    -- The same content under another time: a plain `git status` writes what it finds into the index.
    assert(vim.uv.fs_utime(dir .. "/file.txt", 1000000000, 1000000000))
    local function index()
      local f = assert(io.open(dir .. "/.git/index", "rb"))
      local bytes = f:read("*a")
      f:close()
      return bytes
    end
    local before = index()
    local rows
    repos.collect({ dir }, { has_gh = false }, function(r)
      rows = r
    end)
    assert.is_true(vim.wait(15000, function()
      return rows ~= nil
    end, 20))
    local after = index()
    git("status", "--short") -- the same question by hand does write: the case tests what it says
    local by_hand = index()
    vim.fn.delete(dir, "rf")
    assert.equals(1, rows[1].local_state.changed)
    assert.is_true(before == after, "the index was written")
    assert.is_false(before == by_hand)
  end)

  it("starts no program the repository names @spawn", function()
    if vim.fn.has("win32") == 1 or not pcall(require, "lib.nvim.git.safe") then
      print("n/a  needs a shell and lib.nvim.git.safe")
      return
    end
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local marker, monitor = dir .. "/.git/ran", dir .. "/.git/monitor.sh"
    local function git(...)
      local res = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
      assert.equals(0, res.code, res.stderr)
    end
    git("init", "-q")
    vim.fn.writefile({ "#!/bin/sh", ": > '" .. marker .. "'" }, monitor)
    assert(vim.uv.fs_chmod(monitor, 448)) -- 0700
    vim.fn.writefile({ "one" }, dir .. "/file.txt")
    git("add", "file.txt")
    git("config", "core.fsmonitor", monitor)
    git("status", "--short")
    assert.is_not_nil(vim.uv.fs_stat(marker), "a plain git runs it: the case tests what it says")
    vim.fn.delete(marker)
    local rows
    repos.collect({ dir }, { has_gh = false }, function(r)
      rows = r
    end)
    assert.is_true(vim.wait(15000, function()
      return rows ~= nil
    end, 20))
    local ran = vim.uv.fs_stat(marker)
    vim.fn.delete(dir, "rf")
    assert.equals(1, rows[1].local_state.changed)
    assert.is_nil(ran, "the program of the repository ran")
  end)

  it("an answer of gh that is not what was asked for ends the question all the same", function()
    local function ci(out, view)
      repos.reset()
      local exec = fake({
        [STATUS] = { 0, "## main\n" },
        [LIST] = { 0, out },
        ["gh run view 9 --json jobs"] = { 0, view },
      })
      local rows = collect({ "/r/a" }, { exec = exec, has_gh = true })
      assert.is_not_nil(rows, "collect never answered: " .. out)
      assert.is_string(repos.format(rows[1]))
      return rows[1]
    end
    for _, out in ipairs({ "null", "[null]", "[1]", '{"message":"x"}', '"x"', "" }) do
      assert.equals("unavailable", ci(out).ci, out)
    end
    local failed =
      '[{"databaseId":9,"status":"completed","conclusion":"failure","headSha":"d","url":null}]'
    for _, view in ipairs({
      "null",
      '{"jobs":null}',
      '{"jobs":[null]}',
      '{"jobs":[{"conclusion":"failure","steps":null}]}',
      '{"jobs":[{"conclusion":"failure","steps":[null]}]}',
    }) do
      local row = ci(failed, view)
      assert.equals("red", row.ci, view)
      assert.is_nil(row.run_url)
    end
  end)

  describe("asked again while the first answer is still out", function()
    --- An executor whose answers are given by hand: `waiting[i](code, stdout, stderr)`.
    local function by_hand()
      local waiting = {}
      return function(cmd, _, on_done)
        waiting[#waiting + 1] = { cmd = table.concat(cmd, " "), answer = on_done }
      end,
        waiting
    end

    local function run(sha, conclusion)
      return ('[{"databaseId":9,"status":"completed","conclusion":"%s","headSha":"%s","url":"u"}]'):format(
        conclusion,
        sha
      )
    end

    it("the older answer of git does not replace the newer one", function()
      local exec, waiting = by_hand()
      local row
      for _ = 1, 2 do
        repos.collect({ "/r/a" }, { exec = exec, has_gh = false, force = true }, function(rows)
          row = rows[1]
        end)
      end
      waiting[2].answer(0, "## main\n", "")
      waiting[1].answer(0, "## main [ahead 1]\n M a\n", "")
      assert.equals("clean", row.local_state.state)
    end)

    it("nor does the older answer of gh, before or after it looked at the jobs", function()
      for _, jobs_asked in ipairs({ false, true }) do
        repos.reset()
        local exec, waiting = by_hand()
        local answered = 0
        local row
        local function ask()
          repos.collect({ "/r/a" }, { exec = exec, has_gh = true, force = true }, function(rows)
            answered, row = answered + 1, rows[1]
          end)
        end
        ask() -- 1 git, 2 gh
        waiting[1].answer(0, "## main\n", "")
        if jobs_asked then
          waiting[2].answer(0, run("a", "failure"), "") -- 3: the jobs of the failed run
        end
        ask()
        local n = #waiting
        waiting[n - 1].answer(0, "## main\n", "")
        waiting[n].answer(0, run("b", "success"), "")
        if jobs_asked then
          waiting[3].answer(0, '{"jobs":[]}', "")
        else
          waiting[2].answer(0, run("a", "success"), "")
        end
        assert.equals(2, answered)
        assert.equals("green", row.ci)
        assert.equals("b", row.sha)
      end
    end)
  end)

  it("throttles: a second collect inside the interval asks nobody, force asks again", function()
    local exec, calls = fake({ [STATUS] = { 0, "## main\n" }, [LIST] = { 0, "[]" } })
    collect({ "/r/a" }, { exec = exec, has_gh = true })
    assert.equals(2, #calls)
    collect({ "/r/a" }, { exec = exec, has_gh = true })
    assert.equals(2, #calls)
    collect({ "/r/a" }, { exec = exec, has_gh = true, force = true })
    assert.equals(4, #calls)
  end)

  it("the local question has a shorter interval than the CI question", function()
    local exec, calls = fake({ [STATUS] = { 0, "## main\n" }, [LIST] = { 0, "[]" } })
    collect({ "/r/a" }, { exec = exec, has_gh = true })
    -- a zero local interval asks git again; the CI interval (default 60 s) holds gh back
    collect({ "/r/a" }, { exec = exec, has_gh = true, local_interval_ms = 0 })
    assert.equals(3, #calls)
    assert.matches("git status", calls[3])
  end)

  it("answers once for several repositories and keeps their order", function()
    local exec = fake({ [STATUS] = { 0, "## main\n" }, [LIST] = { 0, "[]" } })
    local n = 0
    repos.collect({ "/r/b", "/r/a" }, { exec = exec, has_gh = true }, function(rows)
      n = n + 1
      assert.equals("b", rows[1].name)
      assert.equals("a", rows[2].name)
    end)
    assert.equals(1, n)
  end)

  it("answers at once when nothing is due", function()
    local n = 0
    repos.collect({}, { exec = fake({}), has_gh = true }, function()
      n = n + 1
    end)
    assert.equals(1, n)
  end)
end)

describe("terminal.repos.panel", function()
  before_each(function()
    repos.reset()
    panel.close()
  end)
  after_each(function()
    panel.close()
  end)

  it("lines say what to do when there is no repository", function()
    assert.matches("open a terminal", panel.lines({})[1])
  end)

  it("opens a float with one line per repository and closes with q", function()
    local exec =
      fake({ [STATUS] = { 0, "## main...origin/main [ahead 1]\n" }, [LIST] = { 0, "[]" } })
    local buf = panel.open({
      timer = false,
      list = function()
        return { { root = "/r/alpha" }, { root = "/r/beta" } }
      end,
      collect = { exec = exec, has_gh = true },
    })
    assert.is_true(panel.is_open())
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert.equals(2, #lines)
    assert.matches("alpha", lines[1])
    assert.matches("beta", lines[2])
    assert.matches("ahead 1", lines[1])
    vim.api.nvim_feedkeys("q", "x", false)
    assert.is_false(panel.is_open())
  end)

  it("draws our border until 'winborder' is set", function()
    if vim.fn.exists("&winborder") == 0 then
      print("n/a  'winborder' came with Neovim 0.11")
      return
    end
    local winborder, seen = vim.o.winborder, {}
    for _, option in ipairs({ "", "double" }) do
      vim.o.winborder = option
      panel.open({
        timer = false,
        list = function()
          return {}
        end,
        collect = { exec = fake({}), has_gh = false },
      })
      seen[#seen + 1] = vim.api.nvim_win_get_config(0).border[1]
      panel.close()
    end
    vim.o.winborder = winborder
    assert.same({ "╭", "╔" }, seen)
  end)

  it("closed with :q and opened again at once, it stays open and leaves no timer", function()
    local opts = {
      list = function()
        return {}
      end,
      collect = { exec = fake({}), has_gh = true },
    }
    local original = vim.uv.new_timer
    local timers = {}
    -- Test double: the real timers, remembered; restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.new_timer = function()
      local timer = original()
      timers[#timers + 1] = timer
      return timer
    end
    panel.open(opts)
    vim.cmd("quit")
    local buf = panel.open(opts)
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.new_timer = original
    -- What the first panel scheduled runs before this does.
    local later = false
    vim.schedule(function()
      later = true
    end)
    assert.is_true(vim.wait(5000, function()
      return later
    end, 10))
    assert.is_true(panel.is_open())
    assert.is_true(vim.api.nvim_buf_is_valid(buf))
    panel.close()
    assert.equals(2, #timers)
    for _, timer in ipairs(timers) do
      assert.is_true(timer:is_closing())
    end
  end)

  it("y copies the approval command of the line under the cursor", function()
    local runs = vim.json.encode({
      {
        databaseId = 9,
        status = "completed",
        conclusion = "failure",
        name = "ci",
        headSha = "d",
        url = "https://github.com/o/streamtap/actions/runs/9",
      },
    })
    local refused = vim.json.encode({
      jobs = {
        { conclusion = "failure", steps = { { name = "Set up runner", conclusion = "failure" } } },
      },
    })
    local exec = fake({
      [STATUS] = { 0, "## main\n" },
      [LIST] = { 0, runs },
      ["gh run view 9 --json jobs"] = { 0, refused },
    })
    panel.open({
      timer = false,
      list = function()
        return { { root = "/r/streamtap" } }
      end,
      collect = { exec = exec, has_gh = true },
    })
    vim.fn.setreg("+", "")
    vim.fn.setreg('"', "")
    vim.api.nvim_feedkeys("y", "x", false)
    assert.equals("testing ci trust o/streamtap d", vim.fn.getreg('"'))
  end)
end)

describe("terminal.repos.panel keys (repos.keymaps)", function()
  local config = require("terminal.config")
  local opts = {
    timer = false,
    list = function()
      return {}
    end,
    collect = { exec = fake({}), has_gh = true },
  }

  --- The keys bound in the float, sorted.
  ---@return string
  local function bound()
    local keys = vim.tbl_map(function(map)
      return map.lhs
    end, vim.api.nvim_buf_get_keymap(panel.open(opts), "n"))
    table.sort(keys)
    return table.concat(keys, " ")
  end

  before_each(function()
    repos.reset()
    panel.close()
    config.setup({})
  end)
  after_each(function()
    panel.close()
    config.setup({})
  end)

  it("the defaults are r, y, <CR>, q and <Esc>", function()
    assert.equals("<CR> <Esc> q r y", bound())
  end)

  it("an action moves to another key or several, the next time the float opens", function()
    assert.equals("<CR> <Esc> q r y", bound())
    assert.same(
      {},
      config.setup({ repos = { keymaps = { refresh = "R", copy = { "c", "C" }, close = { "x" } } } })
    )
    panel.close()
    assert.equals("<CR> C R c x", bound())
    vim.api.nvim_feedkeys("x", "x", false)
    assert.is_false(panel.is_open())
  end)

  it("false drops one action and leaves the others", function()
    config.setup({ repos = { keymaps = { open = false, close = false } } })
    assert.equals("r y", bound())
  end)

  it("preset = false and keymaps = false bind nothing", function()
    config.setup({ repos = { keymaps = { preset = false } } })
    assert.equals("", bound())
    panel.close()
    assert.same({}, config.setup({ repos = { keymaps = false } }))
    assert.equals("", bound())
  end)

  it("setup() reports an action that does not exist", function()
    local said = {}
    local original = vim.notify
    -- Test double: what is said, remembered; restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      said[#said + 1] = msg
    end
    config.setup({ repos = { keymaps = { refrsh = "R" } } })
    require("terminal.bindings.repo_keys").register()
    vim.wait(200, function()
      return #said > 0
    end, 10)
    vim.notify = original
    assert.matches("refrsh %(did you mean refresh%?%)", table.concat(said, " "))
  end)

  it("setup() makes the actions known without loading the float or the repository data", function()
    local kept = {}
    local mods =
      { "terminal", "terminal.repos", "terminal.repos.panel", "terminal.bindings.repo_keys" }
    for _, mod in ipairs(mods) do
      kept[mod], package.loaded[mod] = package.loaded[mod], nil
    end
    require("terminal").setup({})
    local loaded = {
      panel = package.loaded["terminal.repos.panel"] ~= nil,
      keys = package.loaded["terminal.bindings.repo_keys"] ~= nil,
    }
    for _, mod in ipairs(mods) do
      package.loaded[mod] = kept[mod]
    end
    assert.same({ panel = false, keys = true }, loaded)
  end)
end)

describe("terminal.repos adopt (User ReposcopeCloned)", function()
  before_each(function()
    repos.reset()
    panel.close()
  end)
  after_each(function()
    repos.reset()
    panel.close()
    pcall(vim.api.nvim_del_augroup_by_name, "terminal.repo_cloned")
  end)

  it("adopted roots follow the terminal roots, once", function()
    assert.is_true(repos.adopt("/tmp/new-clone/"))
    assert.is_false(repos.adopt("/tmp/new-clone"))
    assert.is_false(repos.adopt(""))
    local roots = repos.open_roots(function()
      return { { root = "/a" }, { root = "/tmp/new-clone" } }
    end)
    assert.same({ "/a", "/tmp/new-clone" }, roots)
    assert.same(
      { "/a", "/tmp/new-clone" },
      repos.open_roots(function()
        return { { root = "/a" } }
      end)
    )
  end)

  it("a clone named in another spelling than its terminal's root is one row", function()
    local base = vim.fn.tempname()
    vim.fn.mkdir(base .. "/clone", "p")
    local root = require("lib.nvim.fs.normkey")(base .. "/clone")
    local spelled = base .. "/./clone"
    if vim.fn.has("win32") == 1 then
      spelled = (root:gsub("/", "\\"))
    elseif vim.uv.fs_symlink(base, base .. "-link") then
      spelled = base .. "-link/clone"
    end
    repos.adopt(spelled)
    local roots = repos.open_roots(function()
      return { { root = root } }
    end)
    vim.fn.delete(base .. "-link")
    vim.fn.delete(base, "rf")
    assert.are_not.equals(root, spelled)
    assert.same({ root }, roots)
  end)

  it("the event adopts the path; a failed payload is ignored", function()
    -- the switches off, so only the event's own handler acts (config.get() without a path was always nil here)
    local switches_off = {
      window_options = { enable = false },
      auto_insert = { enable = false },
      kitty = { enable = false },
    }
    require("terminal.bindings.autocmds").setup(switches_off --[[@as Terminal.Config]])
    vim.api.nvim_exec_autocmds(
      "User",
      { pattern = "ReposcopeCloned", data = { path = "/tmp/ev", url = "u" } }
    )
    vim.api.nvim_exec_autocmds("User", { pattern = "ReposcopeCloned" })
    assert.same(
      { "/tmp/ev" },
      repos.open_roots(function()
        return {}
      end)
    )
  end)
end)

describe("terminal.repos times (repos.*_ms)", function()
  local config = require("terminal.config")
  before_each(function()
    repos.reset()
    panel.close()
  end)
  after_each(function()
    panel.close()
    config.setup({})
  end)

  it("has the old values as defaults", function()
    config.setup({})
    assert.equals(15000, config.get("repos.refresh_ms"))
    assert.equals(5000, config.get("repos.local_interval_ms"))
    assert.equals(60000, config.get("repos.ci_interval_ms"))
    assert.equals(15000, config.get("repos.timeout_ms"))
  end)

  it("reports 0, negative, fractional and non-numbers, and keeps the default", function()
    local keys = { "refresh_ms", "local_interval_ms", "ci_interval_ms", "timeout_ms" }
    for _, bad in ipairs({ 0, -1, 100.5, 0 / 0, math.huge, "100" }) do
      for _, key in ipairs(keys) do
        local problems = config.setup({ repos = { [key] = bad } })
        assert.equals(1, #problems, key .. " = " .. tostring(bad))
        assert.matches("repos." .. key, problems[1], 1, true)
        assert.equals(require("terminal.config.DEFAULTS").repos[key], config.get("repos." .. key))
      end
    end
    assert.equals(1, #config.setup({ repos = { refresh_ms = 49 } }))
    assert.same({}, config.setup({ repos = { refresh_ms = 50, timeout_ms = 1 } }))
  end)

  it("asks git and gh again after the configured intervals", function()
    local exec, calls = fake({ [STATUS] = { 0, "## main\n" }, [LIST] = { 0, "[]" } })
    local function ask()
      collect({ "/r/a" }, { exec = exec, has_gh = true })
      vim.wait(20)
    end
    config.setup({ repos = { local_interval_ms = 1 } })
    ask()
    ask()
    assert.equals(3, #calls, "git twice, gh once")
    repos.reset()
    config.setup({ repos = { ci_interval_ms = 1 } })
    ask()
    ask()
    assert.equals(6, #calls, "git once, gh twice")
  end)

  it("stops a git or gh process after repos.timeout_ms", function()
    config.setup({ repos = { timeout_ms = 1234 } })
    local seen = {}
    local kept_git, kept_system = package.loaded["lib.nvim.git"], vim.system
    package.loaded["lib.nvim.git"] = {
      run_async = function(_, opts)
        seen.git = opts.timeout_ms
      end,
    }
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(_, opts)
      seen.gh = opts.timeout
      return {}
    end
    repos.default_exec({ "git", "status" }, ".", function() end)
    repos.default_exec({ "gh", "run" }, ".", function() end)
    package.loaded["lib.nvim.git"], vim.system = kept_git, kept_system
    assert.same({ git = 1234, gh = 1234 }, seen)
  end)

  it("the float has the border of repos.border, also against 'winborder'", function()
    ---@param opts table
    ---@return any border as nvim_win_get_config reports it, after the first redraw
    local function border_with(opts)
      config.setup(opts)
      local buf = panel.open({
        list = function()
          return {}
        end,
        collect = { exec = fake({}), has_gh = false },
        timer = false,
      })
      vim.wait(1000, function()
        return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]:find("no repositories", 1, true)
          ~= nil
      end, 5)
      local border = vim.api.nvim_win_get_config(vim.fn.bufwinid(buf)).border
      panel.close()
      return border
    end
    assert.equals("╭", border_with({})[1])
    assert.equals("╔", border_with({ repos = { border = "double" } })[1])
    assert.equals("x", border_with({ repos = { border = { "x" } } })[1])
    local none = border_with({ repos = { border = "none" } })
    assert.is_true(none == nil or none == "none", vim.inspect(none))
    if vim.fn.exists("&winborder") == 1 then
      local winborder = vim.o.winborder
      vim.o.winborder = "double"
      local unset = border_with({})
      local single = border_with({ repos = { border = "single" } })
      local empty = border_with({ repos = { border = "" } })
      vim.o.winborder = winborder
      assert.equals("╔", unset[1])
      assert.equals("┌", single[1])
      assert.is_true(empty == nil or empty == "none", vim.inspect(empty))
    end
  end)

  it("redraws the float every repos.refresh_ms", function()
    config.setup({ repos = { refresh_ms = 4321 } })
    local seen
    local original = vim.uv.new_timer
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.new_timer = function()
      return {
        start = function(_, timeout, again)
          seen = { timeout, again }
        end,
        stop = function() end,
        close = function() end,
        is_closing = function()
          return false
        end,
      }
    end
    panel.open({
      list = function()
        return {}
      end,
      collect = { exec = fake({}), has_gh = false },
    })
    vim.uv.new_timer = original
    panel.close()
    assert.same({ 4321, 4321 }, seen)
  end)
end)
