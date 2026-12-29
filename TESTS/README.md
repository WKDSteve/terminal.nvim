# Tests

```sh
scripts/test.sh                 # every spec, on testing.nvim
scripts/test.sh --file native   # only spec files whose name contains "native"
```

The runner is [testing.nvim](https://github.com/WKDSteve/testing.nvim); `scripts/test.sh`
finds it and `lib.nvim` (`$TESTING_NVIM_DIR` / `$LIB_NVIM_DIR`, `.deps/`, a sibling checkout,
the plugin manager's folder) and exits non-zero when anything is missing or red.

| Spec | Covers |
|---|---|
| `config_spec.lua` | defaults, merge, validation (event names included) |
| `layout_spec.lua` | pure window geometry |
| `registry_spec.lua` | registry, project/name resolution (also for a directory named by the caller, `resolve_dir`), backend detection |
| `native_spec.lua` | the native backend on real windows and jobs |
| `api_spec.lua` | the public facade on the native backend; a directory per call (`target.dir`: the folder's terminal, its name and project, every spelling one terminal, what is not a directory refused) |
| `switch_spec.lua` | several terminals in one window: the swap and what refuses it, `new` / `next` / `prev` / `switch`, the terminal that appears when one is closed, the keys in the terminals' buffers |
| `tab_keys_spec.lua` | the plain keys in a terminal (`+`, `-`, `?`, Ctrl-+, Ctrl-?) and their modes, the question before closing, the name asked for, `rename` |
| `bar_spec.lua` | the bar: what fits into a width; the frame of every border, the winbar, the signs for new output and an ended job, clicks, the settings |
| `overview_spec.lua` | the window of `<A-?>`: its lines, its keys, going back in the mode it came from, keys that stay with other actions |
| `projects_spec.lua` | two projects with the same names and numbers, the working directory in the other one: the keys of the overview, clicks in the bar, names given in a terminal |
| `tree_action_spec.lua` | the action `terminal.here` at `lib.nvim.tree.registry`: what `setup()` registers (the `tree` option, key, `false`, values that are refused), the folder a node stands for, a real terminal started there and found again |
| `bindings_spec.lua` | keymaps, autocommands, `:Terminal` |
| `usrcmds_help_spec.lua` | every `:Terminal` flag has a one-line description for the option float; the layout texts hold for tmux/WezTerm too, and no text names a key |
| `status_spec.lua` | the status dataset, escape sequences, exporters, the delta gate, UI attach |
| `navigate_spec.lua` | window navigation, hand-off commands, the in-flight guard |
| `wezterm_backend_spec.lua` | the WezTerm backend and the facade on it (fake `wezterm cli`) |
| `tmux_backend_spec.lua` | the tmux backend, the tmux status exporter (ownership, `$NVIM`), the facade on it (fake `tmux`) |
| `conformance_spec.lua` | one contract run against every backend |
| `pin_adopt_spec.lua` | pin (order, preflight, ping, restore) and adopt |
| `security_spec.lua` | seeded property specs (xorshift32): quoting, escapes, tmux arguments |
| `health_spec.lua` | `:checkhealth terminal` |
| `sheets_spec.lua` | the test sheets of `sheets/`: keys and `:Terminal` commands in a child editor with a UI attached, typed into real shells (`sh`, `cmd.exe`); WezTerm is the fake `wezterm cli`, what only a real multiplexer shows is their `manual`; `terminal-status-tmux-real` and `terminal-status-tmux-nvim` start real tmux servers of their own (private sockets; without tmux they are skipped), the second one with a Neovim inside a Neovim's `:terminal` and with a server that inherited `$NVIM`; `terminal-session-moved` and `terminal-session-folder` drive the real sessions.nvim (optional, found like the dependencies by `minimal_init.lua`, skipped without it) |
| `ask_spec.lua` | the ask bridge: `$NVIM_ASK` in native terminals (real jobs), the user's env wins, `ask.enable = false`, no lib.nvim bridge, the health lines |
| `collector_spec.lua` | the branch lookup (`.git/HEAD` mtime cache, the root memo, buffers that have no directory) |
| `context_spec.lua` | project root and registry key against the real editor (8.3 short names, symlinks) |
| `exec_spec.lua` | the shared process runner: exit codes, stdin, timeouts, signals, no shell |
| `errors_spec.lua` | how a failed multiplexer call is worded: first line, hints for known causes, debug log of the rest |
| `limits_spec.lua` | input without a length of its own: the linear replacements against the old pattern code, timing bounds |

`sheets/_tmux.lua` starts the private tmux servers of a sheet (own socket, configuration and home; they end
with the sheet, also when it fails or its editor is killed) and reads the status line off an attached client.

`support/fakes.lua` is a fake `wezterm cli` (with tabs and `list-clients`) and a fake `tmux` that parses
arguments the way tmux does (a trailing `;`). `support/jobs.lua` holds the non-interactive jobs,
`support/env.lua` clears `$TMUX`, `$TMUX_PANE`, `$WEZTERM_PANE`, `$NVIM` so a run inside a multiplexer
behaves like one outside (every spec file starts with it).

## Conventions

The spec headers switch off `need-check-nil` and `undefined-field` for the whole file on purpose, and the
second line of each header says why: a nil in a spec body fails the next assertion anyway, and luassert's
`assert.*` and the stubbed `vim.*` fields are not in the language server's annotations. A test double that
replaces a `vim.*` function (or a plugin function such as `exporter.run`) carries a
`---@diagnostic disable-next-line: duplicate-set-field` with a one-line reason above it.
A case that depends on the platform is **registered only where it can run** (`if vim.fn.has("linux") == 1 then
it(...) end`), and its platform-independent part is a pure function that is tested everywhere (the
`/proc/<pid>/stat` line parser, for instance). The runner never counts a skipped case as green, and a case
that returns early passes without checking anything, so neither `pending()` nor an early `return` is used for
that. `pending("reason")` is left for what only the run can find out (a volume without 8.3 names, no
privilege for a symlink, a `lib.nvim` that is too old for one check) and is reported as skipped.

## What the specs cannot do — and what covers it

A headless Neovim on **Windows** gives a terminal job a closed stdin: interactive shells
exit at once and writing to the job hangs the editor. So the specs use long-running
non-interactive programs (`support/jobs.lua`) and *record* what `send` would write.
`live/smoke.lua` does the real thing inside a real UI — run it before a release:

```sh
SMOKE_OUT=/tmp/terminal-smoke.txt nvim -u NONE -i NONE -c "luafile TESTS/live/smoke.lua"
```

The other live scripts (`wezterm.lua`, `navigate.lua`, `pin.lua` inside a WezTerm pane; `tmux.lua`
headless against a private tmux server, on Windows with `TMUX_LIVE_WSL=<distro>`; `nested.lua`, the
tmux status exporter's ownership test against a real process tree, Linux/macOS) each write one line per
check and end in `RESULT ok` / `RESULT failed`.

## A Windows crash to know about

Neovim 0.12 on Windows can die with `0xC0000005` when a terminal is closed within a few
hundred milliseconds of a resize or of another terminal job ending. `support/jobs.lua`
`settle()` puts 400 ms in between wherever a spec does that; 300–500 ms of distance never
crashed. It is a Neovim/ConPTY timing issue; the plugin keeps clear of it where it can (a terminal
is stopped before its windows are closed, see `docs/architecture.md`), and `native_spec.lua` has a
case for the one order that does crash (a running terminal in two windows).

## The data of the machine

`minimal_init.lua` loads `isolate.lua`: a spec sees none of the variables that name data, git has none of its
pointers and reads no global or system config, the home folder is an empty one on Windows, and `stdpath()` points
into a throwaway folder outside a child editor of testing.nvim. `isolation_spec.lua` proves it with a decoy folder.

The test sheets load `isolate_git.lua` themselves (`sheets/_helpers.lua`); `sheet_git_spec.lua` proves it.
