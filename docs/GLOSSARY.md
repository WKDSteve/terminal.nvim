# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in terminal.nvim and where to read
more. How to use the command is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Backends and multiplexers](#backends-and-multiplexers)
- [Status, sessions and repositories](#status-sessions-and-repositories)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Terminal** | A shell or command with a name, belonging to one project (the git root). It keeps running while hidden. | [commands.md](commands.md) |
| **Default terminal, run terminal** | `main` is the first terminal of a project and what a call without a name means (`default_name`); `run` is where `:Terminal run` types (`run.name`). | [commands.md](commands.md) |
| **Number** | Every terminal has one in its project: `main` is 1, the others get the smallest free number from 2 up and keep it until they are closed. `3<A-h>` is the terminal with number 3, whatever its name. | [commands.md](commands.md#numbers) |
| **Terminal in use** | The one the cursor is in, else the one of this project that had the cursor last (none yet: the running one with the lowest number). `<A-h>` is about it. | [commands.md](commands.md#numbers) |
| **Switch** | Another terminal of the project takes the place of the one in this window; the window stays. | [commands.md](commands.md#switching-in-one-window) |
| **Bar** | The line in a terminal's frame or winbar: its name and the numbers of the project's terminals, `*` for new output, `x` for ended. | [commands.md](commands.md#the-bar) |
| **Overview** | `<A-?>`: the project's terminals with number, state and command; a digit goes to one. | [commands.md](commands.md#the-overview) |
| **Layout** | Where a terminal is shown: `float`, `split`, `vsplit` or `tab`. | [configuration.md](configuration.md) |
| **Hide / close** | `hide` closes the window and keeps the job; `close` stops the job and removes the terminal. | [commands.md](commands.md) |
| **Send** | Types a line, selection or file into a terminal. Nothing runs without `--exec`, which adds Enter. | [commands.md](commands.md#typing-versus-executing) |
| **Run, `--direct`** | `run` types a command into a terminal and presses Enter; with `--direct` the command is the job itself, with no shell in between. | [commands.md](commands.md#run) |
| **argv list** | The words of a command, one by one (Lua `run`); each is quoted for the terminal's shell, so it stays data. | [commands.md](commands.md#run) |
| **Directory terminal** (`--dir`, "Terminal here") | A terminal of its own for a folder, named after it, also offered on files and folders in a tree view. | [commands.md](commands.md#a-directory-per-call) |
| **Cheatsheet** | `:Terminal cheat`: notes for the shell this terminal runs, one section at a time; your own Markdown sheets work too. | [cheatsheet.md](cheatsheet.md) |
| **Ask bridge** (`$NVIM_ASK`) | A script in a native terminal, for example a git hook, asks you with a Neovim dialog. | [ask.md](ask.md) |

## Backends and multiplexers

| Term | Meaning here | More |
| --- | --- | --- |
| **Backend** | Where a terminal lives: `native` (Neovim's `:terminal`, also what `auto` means), `tmux` or `wezterm` (panes). | [backends.md](backends.md) |
| **Pin** | Restarts a native terminal as a tmux or WezTerm pane, so it outlives Neovim. A restart, not a move: old output is gone. | [commands.md](commands.md#pin-and-adopt) |
| **Adopt** | Shows the screen of a pane in a read-only buffer. | [commands.md](commands.md#pin-and-adopt) |
| **Navigation hand-off** | At Neovim's edge a window key focuses the neighbouring tmux or WezTerm pane. | [navigation.md](navigation.md) |

## Status, sessions and repositories

| Term | Meaning here | More |
| --- | --- | --- |
| **Status export, exporter** | Neovim tells WezTerm or tmux its mode, file, branch and diagnostics; one exporter per receiver. | [status.md](status.md) |
| **Passthrough** (`allow-passthrough`) | The tmux option without which the status sent to WezTerm from inside tmux does not arrive. | [tmux.md](tmux.md#tmuxconf) |
| **Sidecar** | The file beside a sessions.nvim session that holds the terminals of the project. It saves definitions, not processes. | [sessions.md](sessions.md) |
| **Repository status** | `:Terminal repos`: local git state and CI result per repository with an open terminal. | [repos.md](repos.md) |
| **Waiting for approval** | The runner guard of testing.nvim refused the CI job of a commit nobody has approved yet. It is not a failing test. | [repos.md](repos.md#waiting-for-approval) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
