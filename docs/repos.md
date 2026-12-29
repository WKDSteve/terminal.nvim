# Repository status

`:Terminal repos` opens a float with one line per repository in which a terminal is open, so a
red or stuck CI run, an unpushed commit or a dirty checkout is seen at a glance:

```
streamtap                local: clean                  CI: waiting for approval   -> testing ci trust o/streamtap abc1234
terminal.nvim            local: 3 changed, ahead 1     CI: green
```

Which repositories: the project roots of the terminals terminal.nvim knows (all projects, not
just the current one). Two terminals in one project show one line.
A repository cloned with reposcope.nvim joins the list too, without a terminal: terminal.nvim
listens (softly) for `User ReposcopeCloned` (`data = { path, url }`) and redraws an open panel.

## Local state

From `git status --porcelain=v1 -b`: `clean`, `N changed` (staged, unstaged and untracked files
alike: in a shared checkout the changes of other sessions count too), `ahead N` (not pushed),
`behind N`. Asked at most every 5 seconds per repository (`repos.local_interval_ms`).

## CI state

From `gh run list --event push`: the runs of the **newest pushed commit** (all its workflows);
the worst state wins.

| Shown | Meaning |
|---|---|
| `green` | every run succeeded |
| `RED` | a run failed in a step of the workflow |
| `running` | a run is in progress |
| `queued (runner off?)` | a run waits for a runner |
| `waiting for approval` | the runner guard refused the job; the command to approve follows the line |
| `cancelled`, `skipped`, `no run` | as named |
| `n/a (reason)` | `gh` is not installed, not logged in or offline; the reason is `gh`'s first message line |

Asked at most once a minute per repository (`repos.ci_interval_ms`). An offline
machine or a missing `gh` is a message in the line, never an error.

### Waiting for approval

The runner guard of testing.nvim (`docs/RUNNER-GUARD.md`) cancels the job of a commit of a public
repository that has not been reviewed. GitHub reports that as a plain `failure`. It is told from
a real failure by the steps: in a refused run every failed job failed only in its setup step
(`Set up runner`; `Set up job` on a GitHub-hosted runner), so no step of the workflow ran. That was
measured on the refused runs of streamtap (2026-11-03). If any failed job failed in another step
the run is `RED`.

## Keys in the float

| Action | Default | Does |
|---|---|---|
| `refresh` | `r` | ask `git` and `gh` again now (ignores the intervals) |
| `copy` | `y` | copy the approval command of the line (`testing ci trust <owner/repo> <sha>`) |
| `open` | `<CR>` | open the newest run of the line in the browser |
| `close` | `q`, `<Esc>` | close |

The keys are set with `repos.keymaps`, in the same way as [`keymaps`](BINDINGS.md#keymaps): a string
moves an action, a list binds several keys, `false` drops it, and `preset = false` (or
`repos = { keymaps = false }`) binds none, so the float is left with `:q`. A list replaces the default
list. A key given to two actions goes to the later one in the table above. A change holds for the next
time the float opens.

```lua
require("terminal").setup({
  repos = { keymaps = { refresh = "R", copy = { "y", "c" }, open = false } },
})
```

## Intervals

The float refreshes itself every 15 seconds while it is open. A refresh asks only what is due, so the
two intervals above are lower bounds: a question goes out at the next refresh after its interval has
passed, or at once with `r`. One `git` or `gh` process that runs longer than 15 seconds is stopped.
All four times are options, in milliseconds (whole numbers from 1; `refresh_ms` from 50):

```lua
require("terminal").setup({
  repos = {
    refresh_ms = 15000,
    local_interval_ms = 5000,
    ci_interval_ms = 60000,
    timeout_ms = 15000,
  },
})
```

`refresh_ms` holds for the next time the float opens, the other three from the next question on. A
value outside its range is reported by `setup()` and the default stays. A short `ci_interval_ms`
together with a short `refresh_ms` asks GitHub often and can run into its rate limit.

## Border

`repos.border` is the border of the float (default `"rounded"`): the same values as `float.border`
([configuration.md](configuration.md)), a style name or a list of border pieces. `"none"` also drops
the title. It holds for the next time the float opens. To follow Neovim's own setting, pass a style
name from there: `border = vim.o.winborder` (empty, its default, means no border). That works for a
style name only: a `winborder` that spells out its own characters (`"+,-,+,|,..."`) is reported and
the default stays; pass those as a list.

## Not covered

A desktop/web view of the same data is a separate task (tasks-desktop). Review the commit before
you run the approval command: it trusts the whole range up to that commit.
