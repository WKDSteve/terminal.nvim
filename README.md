![terminal-nvim](assets/icons/terminal-nvim/png/terminal-nvim-128.png)

> **Beta stage — active development.** This repository is past its first shape and in
> active use, but the surface is not frozen: breaking changes are still possible. Pin a
> commit or tag if you depend on it.

# terminal.nvim

```
████████╗███████╗██████╗ ███╗   ███╗██╗███╗   ██╗ █████╗ ██╗
╚══██╔══╝██╔════╝██╔══██╗████╗ ████║██║████╗  ██║██╔══██╗██║
   ██║   █████╗  ██████╔╝██╔████╔██║██║██╔██╗ ██║███████║██║
   ██║   ██╔══╝  ██╔══██╗██║╚██╔╝██║██║██║╚██╗██║██╔══██║██║
   ██║   ███████╗██║  ██║██║ ╚═╝ ██║██║██║ ╚████║██║  ██║███████╗
   ╚═╝   ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝╚═╝╚═╝  ╚═══╝╚═╝  ╚═╝╚══════╝
                                                            .nvim
```

> Built on [lib.nvim](https://github.com/WKDSteve/lib.nvim) — keymaps, autocommands,
> the `:Terminal` command and notifications all come from it. Pairs well with
> [sessions.nvim](https://github.com/WKDSteve/sessions.nvim),
> [ui.nvim](https://github.com/WKDSteve/ui.nvim) and
> [filetree.nvim](https://github.com/WKDSteve/filetree.nvim), whose own tree offers
> ["Terminal here"](docs/commands.md#terminal-here-in-a-tree-view) on a file or a folder.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Neovim](https://img.shields.io/badge/Neovim-0.11%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)
[![Lua](https://img.shields.io/badge/Lua-5.1%2FLuaJIT-2C2D72?logo=lua&logoColor=white)](https://www.lua.org)
![Status](https://img.shields.io/badge/status-beta-orange)
[![CI](https://github.com/WKDSteve/terminal.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/WKDSteve/terminal.nvim/actions/workflows/ci.yml)
[![wkd](https://img.shields.io/badge/wkd-family-c6ff3d)](https://wkdsteve.github.io/wkd/p/terminal/)

> Part of the [wkd](https://wkdsteve.github.io/wkd/) family — see this plugin's [page](https://wkdsteve.github.io/wkd/p/terminal/) on the site.

Named, per-project terminals in Neovim: a float, split, vsplit or tab that you toggle
with one key, that keeps running while it is hidden, and that you can **type into** from
your buffers — a line, a selection, a file, or a command whose arguments are quoted for
your shell so a file name with a space or a `$(...)` stays data.

```
<A-h>         toggle the terminal       3<A-h>  toggle terminal 3 (1 is main)
<A-+>         a new one, anywhere       <A-n> <A-p> <A-1>..<A-9>  switch (inside a terminal)
<A-?>         the project's terminals and what they do
+  -  ?       in Normal mode of a terminal: new, close (asks), cheatsheet
:Terminal run --direct make test       run a command as the job; the window stays after it ends
:Terminal send selection --exec        type the selection into the terminal and press Enter
```

Every terminal has a number in its project: `main` is 1, the others count from 2. **Changed:**
`1<A-h>` is `main` now; earlier versions opened a separate terminal called "1" beside it. `<A-h>`
without a number hides the terminal you are in, and elsewhere brings back the one you used last
(none used yet, say after a restored session: the running one with the lowest number;
[numbers](docs/commands.md#numbers)). The frame of the window (a split: its winbar) shows them all, with
`*` for new output and `x` for one that has ended:

```
╭─ api ──────────────────────── 1  [2]  3*  4x  + ? ─╮
```

This bar is set with the option `tabs`: `tabs = { enable = false }` switches it off, `float` and
`winbar` one of its two places, `symbols` changes the signs ([all options](docs/configuration.md)).

When a shell ends, the terminal used before it takes its window. One exception: if the option `shell` is a
list and its program, as a full path, equals Neovim's 'shell' option, Neovim closes the terminal itself
after a clean `exit` and no other one appears; give `shell` as a string to avoid that.

The terminal layer is a **backend** behind one API: `native` (Neovim's own `:terminal`, the
default), `tmux` and `wezterm` (terminals as panes of the multiplexer Neovim runs in).
`:Terminal pin` restarts a native terminal as such a pane so it outlives Neovim, and
`:Terminal adopt` shows a pane's screen in a read-only buffer. Beside that, Neovim reports
what it is doing (mode, file, branch, diagnostics) to tmux and WezTerm, and one key moves
from a Neovim window into the neighbouring pane across the border.

## Table of contents

- [Documentation](#documentation)
- [License](#license)

---

## Documentation

Start at [docs/README.md](docs/README.md) — what is where, and which question each page
answers.

### The Basics

- [Requirements](docs/requirements.md) — Neovim version (0.11+, 0.12+ for the WezTerm status export), tmux 3.1+, required plugins.
- [Installation](docs/installation.md) — plugin managers and load-trigger variants.
- [Quickstart](docs/quickstart.md) — the first things to run after installing.

### Configuration

- [All options](docs/configuration.md) — every `setup()` option and its default.
- [Commands](docs/commands.md) / [Bindings cheatsheet](docs/BINDINGS.md) — `:Terminal`, and every key and autocommand the plugin binds.
- [Glossary](docs/GLOSSARY.md) — the terms this plugin uses, and what they mean here.

### Cheatsheet

- [Cheatsheet](docs/cheatsheet.md) — `:Terminal cheat`: pipes, filters, variables, loops and more for the shell the terminal runs (PowerShell, bash, zsh, fish, cmd, common), one section at a time, searchable, your own sheets welcome.

### Navigation

- [Navigation](docs/navigation.md) — one key from Neovim windows into the neighbouring tmux or WezTerm pane.

### Sessions

- [Sessions](docs/sessions.md) — the terminals of a sessions.nvim session are saved with it and reopened (hidden) on load, each in the directory it was started in.
- [Ask Neovim](docs/ask.md) — a git hook, lazygit or any script in a terminal asks you with a Neovim dialog, where it has no terminal to ask on (git hooks on Windows).

### Backends

- [Backends](docs/backends.md) — native windows, tmux panes or WezTerm panes.
- [tmux](docs/tmux.md) — the tmux backend, the status in `status-right`, a `tmux.conf` to start from.

### Status export

- [Repository status](docs/repos.md) — `:Terminal repos`: local state and CI (green, red, waiting for approval by the runner guard) of the repositories of the open terminals.
- [Status export](docs/status.md) — mode, file, branch, diagnostics to tmux (pane options) and WezTerm (tab title, right status).

### Internals

- [Architecture](docs/architecture.md) — core, backends, how a call travels.
- [References](docs/references.md) — the WezTerm, iTerm2, tmux and Neovim documentation the status export and the pane commands rest on.

`:help terminal.nvim` has the short version in Vim help form (`doc/terminal.txt`).

## License

[MIT](LICENSE)

<!-- connections:begin (written by the app-icons tool of the workshop; change integrations.json there, not this block) -->
## Connections

![terminal.nvim: what it uses and what uses it](assets/graphs/terminal.nvim.png)

**Uses**

- [reposcope.nvim](https://github.com/WKDSteve/reposcope.nvim): A repository that reposcope.nvim has just cloned joins the repository status panel of terminal.nvim (`User ReposcopeCloned`). ([picture](assets/graphs/pair/terminal.nvim--reposcope.nvim.png))
- [lib.nvim](https://github.com/WKDSteve/lib.nvim): the shared base of the plugins.

**Used by**

- [dap.nvim](https://github.com/WKDSteve/dap.nvim): With `terminal.enable`, dap.nvim starts the program of the debug adapter (`runInTerminal`) as a job of a named terminal.nvim terminal (`dap:<configuration name>`). ([picture](assets/graphs/pair/dap.nvim--terminal.nvim.png))
- [filetree.nvim](https://github.com/WKDSteve/filetree.nvim): The run key of filetree.nvim (`term_run`) sends a script or a quoted path to the run terminal of terminal.nvim (`terminal.run`, `terminal.send`) when it is installed, else it puts the line on the command line. ([picture](assets/graphs/pair/filetree.nvim--terminal.nvim.png))
- [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim): gitsuite.nvim runs lazygit through the facade of terminal.nvim (`terminal.run`) when that is new enough; its own float is the fallback. ([picture](assets/graphs/pair/gitsuite.nvim--terminal.nvim.png))
- [sandbox.nvim](https://github.com/WKDSteve/sandbox.nvim): sandbox.nvim runs a command in the terminal of terminal.nvim when it is installed (`util.exec_target`). ([picture](assets/graphs/pair/sandbox.nvim--terminal.nvim.png))
- [testing.nvim](https://github.com/WKDSteve/testing.nvim): testing.nvim runs a command in the terminal of terminal.nvim (`terminal.run`) when that is installed. ([picture](assets/graphs/pair/testing.nvim--terminal.nvim.png))
- [ui.nvim](https://github.com/WKDSteve/ui.nvim): The statusline module `terminal_count` of ui.nvim shows the terminals of terminal.nvim, once terminal.nvim is loaded. ([picture](assets/graphs/pair/ui.nvim--terminal.nvim.png))
<!-- connections:end -->
