# Bindings

Everything the plugin binds: keymaps, the `:Terminal` command, and the autocommands. Nothing
else is defined (no other commands, no `<Plug>` mappings). Buffer-local maps exist only in the
terminals and in the windows of this plugin (overview, cheatsheet, repository status).

## Keymaps

Bound at `setup()` unless `keymaps = { preset = false }`. Move one with
`keymaps = { toggle = "<A-x>" }`, drop one with `toggle = false`. A second `setup()` first removes
the maps the first one created (only those that still carry the plugin's description, so a map you
set on the same key afterwards stays), then binds again.

| Action | Default | Mode | Does |
|---|---|---|---|
| `toggle` | `<A-h>` | normal, terminal | Toggle the terminal in use: hides the one the cursor is in, elsewhere brings back the one used last (none yet: the running one with the lowest number). A count picks the terminal with that number (`3<A-h>`; `1<A-h>` is `main`). See [Numbers](commands.md#numbers). |
| `new` | `<A-+>` | normal | Start a terminal with the next free number. A map that is on the key in Normal mode when `setup()` runs stays. In the terminals of this plugin it is bound as below. |
| `normal_mode` | `<Esc>` | terminal | Leave terminal mode (`<C-\><C-n>`). `<C-c>` is not bound: it reaches the shell as its interrupt; add it to the list to leave terminal mode with it. |
| `copy_buffer` | `<C-S-c>` | terminal | Copy the whole terminal buffer (scrollback and screen, trailing blank rows dropped) to the clipboard and say how many lines. Only arrives where the outer terminal passes `<C-S-c>` on (kitty keyboard protocol: WezTerm, kitty, foot, Ghostty); Windows Terminal keeps it for its own copy, so bind another key there, e.g. `copy_buffer = "<A-y>"`. The key is the only way to it: `:Terminal` has no subcommand for the copy. |
| `clear` | off | terminal | Types `cls` when the terminal's shell is cmd.exe or PowerShell and `clear` for every other shell. The shell decides (`shell`, else Neovim's `'shell'`), not the OS: Git Bash or WSL on Windows get `clear`. What is already typed at the prompt is dropped first (Esc for cmd.exe and PowerShell on Windows, Ctrl-E Ctrl-U elsewhere), so the key never runs it. In a terminal whose program has ended it does nothing. Off by default: `<C-l>` clears in the shell itself. |
| `window_left` | `<C-h>` | terminal | Window left; at Neovim's edge the multiplexer focuses the pane on that side ([navigation](navigation.md)). |
| `window_down` | `<C-j>` | terminal | Window down (hands off at the edge). |
| `window_up` | `<C-k>` | terminal | Window up (hands off at the edge). |
| `window_right` | off | terminal | Window right. Off by default so `<C-l>` stays the shell's clear-screen. |
| `nav_left` `nav_down` `nav_up` `nav_right` | off | normal | The same navigation from normal mode, with a count (`3<C-h>`). Off by default: bind them to the keys you use, e.g. `nav_left = "<C-h>"`. |
| `cheatsheet` | off | normal, terminal | Open the cheatsheet of the shell this terminal runs ([cheatsheet.md](cheatsheet.md)). Off by default: bind it, e.g. `cheatsheet = "<A-c>"`. |

### In the terminals of this plugin

Set in the buffer of each native terminal this plugin starts, in terminal and normal mode; no other
buffer gets them, a terminal of another plugin neither (`new` alone is in the first table as well). See
[Switching in one window](commands.md#switching-in-one-window).

| Action | Default | Does |
|---|---|---|
| `new` | `<A-+>` | Start a terminal with the next free number, in this window. |
| `next` / `prev` | `<A-n>` / `<A-p>` | Go to the terminal with the next / previous number, round the ends. |
| `goto` | `<A-%d>` | One key each for terminal 1 to 9; `%d` stands for the digit (a pattern without it is refused). In Lua the name needs brackets: `["goto"] = false`. |
| `overview` | `<A-?>` | Show the terminals of the project and these keys ([The overview](commands.md#the-overview)). |

These are set in **one** mode only. In Normal mode of a terminal a plain key is enough; in terminal mode it
would be typed into the shell.

| Action | Default | Mode | Does |
|---|---|---|---|
| `tab_new` | `+` | normal | Start a terminal with the next free number, in this window. |
| `tab_close` | `-` | normal | Close this terminal. While its shell or command runs it asks first, and the answer starts on "No"; one that has ended closes at once. |
| `tab_help` | `?` | normal | Open the cheatsheet of the shell this terminal runs. |
| `tab_new_named` | `<C-+>` | normal | Ask for a name, then start a terminal with it. Empty: one with a number. `:Terminal new <name>` does the same. |
| `tab_help_insert` | `<C-?>` `<C-S-/>` `<C-S-ß>` | terminal | The same cheatsheet without leaving terminal mode; the key as different terminals and keyboards report it. |

They cover three keys Neovim has in the scrollback: `+` and `-` (first word of the next / previous line; `j^` and
`k^` do that too) and `?` (search backward; `/` and then `N` goes there too). `tab_help = false` gives one
back.

`<C-+>` and `<C-?>` only arrive where the outer terminal passes them on (kitty keyboard protocol). Many terminals
keep Ctrl-+ to enlarge the font. Where one does not arrive, bind another key, e.g.
`tab_help_insert = "<A-c>"`.

A plain key gives way to a key you gave to another action (`next = "+"`, `tab_new = "-"`) and to a map of yours in the terminal's
buffer (from a `TermOpen` autocommand, say). A **global** map on `+`, `-` or `?`, such as `-` for a file tree, is
covered in the terminals; `tab_close = false` keeps it there too.

A key that one of the actions in the first table has stays with that one: who set
`cheatsheet = "<A-?>"` keeps the cheatsheet there. The overview (`:Terminal overview`) then says which
action has no key.

The overview has its own keys, in its window only: `1` to `9`, `<CR>`, `+`, `x`, `q`, `<Esc>`, and the
keys of `toggle`, `new`, `next`, `prev` and `overview`.

### In the cheatsheet window

Normal mode, this window only (`:Terminal cheat`, see [cheatsheet.md](cheatsheet.md#keys-in-the-window)).

| Key | Does |
|---|---|
| `]]` `<Tab>` / `[[` `<S-Tab>` | Next / previous section. |
| `/`, then `n` `N` | Search all sections; next / previous match. |
| `g?` | The `common` sheet; again: back to the shell's. |
| `s` | Pick another sheet. |
| `<CR>` | Type the command on this line into the terminal (no Enter) and close. |
| `q` `<Esc>` | Close. |

### In the repository status window

Normal mode, this window only (`:Terminal repos`, see [repos.md](repos.md#keys-in-the-float)). Set
with `repos = { keymaps = { ... } }`.

| Action | Default | Does |
|---|---|---|
| `refresh` | `r` | Ask `git` and `gh` again now. |
| `copy` | `y` | Copy the approval command of the repository on this line. |
| `open` | `<CR>` | Open the newest CI run of the line in the browser. |
| `close` | `q` `<Esc>` | Close. |

### In a tree view

`setup()` offers the action "Terminal here" (`terminal.here`) to a tree that reads
`lib.nvim.tree.registry`, in its menu and action list. It has no key by default;
`tree = { key = "<leader>t" }` puts it on that key in the tree buffer, `tree = false` offers
nothing.

## Commands

One command, created unless `commands = false`; see [commands.md](commands.md): bare `:Terminal`
toggles the terminal in use, and `:Terminal` with `toggle open new rename next prev overview hide close pin adopt output list repos cheat send run`
does the rest.

`<Tab>` completes the terminal name from the terminals that are open in this project (read when
the key is pressed). `:Terminal send selection` sends exactly the selected characters for a
characterwise (`v`) selection and the block for a blockwise one (made with `$`, every row to its own
end) — when the command line that runs it starts with the range `'<,'>` (or its alias `*`): `:`
pressed in Visual mode (Neovim fills the range in), `:'<,'>Terminal send selection` typed by hand,
or a mapping whose right-hand side starts with `:` and keeps that range (`xnoremap <leader>ts
:Terminal send selection<CR>`; `:<C-u>` would delete the range, so write `:<C-u>'<,'>Terminal send
selection<CR>`, or the cursor line is sent). It sends whole lines for a linewise selection, for a numeric range
(`:2,3Terminal send selection`, also when it covers the lines of an older selection) and for a call
that has no command line at all (a `<Cmd>` mapping, `vim.cmd()` from Lua).

## Autocommands

Each in a named augroup (`terminal.<feature>`); `setup()` clears and rebuilds them, so calling it
twice does not double a handler.

| Group | Event | Does | Option |
|---|---|---|---|
| `terminal.window_options` | `TermOpen` | Local window options for terminal windows. | `window_options.enable` |
| `terminal.kitty_enter` / `kitty_leave` | `VimEnter` / `VimLeavePre` | Kitty padding while editing (only inside Kitty). | `kitty.enable` |
| `terminal.auto_insert` | `auto_insert.events` (default `TermOpen`) | Enter Insert mode in terminal buffers. | `auto_insert.enable` (off by default) |
| `terminal.status` | `ModeChanged` `BufEnter` `BufFilePost` `BufModifiedSet` (Neovim 0.13+: `OptionSet modified`) `DirChanged` `DiagnosticChanged` `RecordingEnter` `RecordingLeave` `FocusGained` `WinEnter` | Publish the status dataset (debounced; see [status.md](status.md)). | `status.enable` |
| `terminal.status` | `UIEnter` | Send the status to a newly attached UI; what was sent to an earlier one is not held back. | `status.enable` |
| `terminal.status` | `VimLeavePre` | Clear the published status (pane options, user variables). | `status.enable` |
| `terminal.status` | `VimEnter` (once) | First publication, only when `setup()` ran before Neovim had started; otherwise it is published at once. | `status.enable` |
| `terminal.bar` | `BufWinEnter` `BufWinLeave` `WinClosed` `WinResized` `VimResized` | Bring the [bar](commands.md#the-bar) of the terminal windows up to date. | `tabs` |
| `terminal.native` | `BufEnter` `WinEnter` | Note which terminal was used last. | none |
| `terminal.native` | `WinNew` `WinClosed` | Note a change of the layout (on Windows a job is not stopped right after one). | none |
| `terminal.native` | `BufWipeout` | Forget the handle of a native terminal whose buffer was wiped by other means (`:bwipeout`, another plugin). One autocommand for all terminals. | none: created with the native backend |
| `terminal.native.exit` | `TermClose`, then `TermEnter` `BufEnter` | Buffer-local: the next key does not delete a terminal that has ended, and one that stays is kept out of terminal mode. | native backend |
| `terminal.native.keep_mode` | `TermLeave` | Terminal mode goes on after a terminal ended (Neovim before 0.11.6 only). | native backend |
| `terminal.repo_cloned` | `User ReposcopeCloned` | Add a freshly cloned repository to the status panel (reposcope.nvim). | none |
| `terminal.sessions` | `User SessionsSavePost` `SessionsLoadPost` `SessionsRenamePost` `SessionsDeletePost` | Save, reopen, move and remove the terminal definitions beside the session (sessions.nvim). | `sessions.enable` |
| `terminal.usrcmds` | `CmdlineLeave` (`:` only) | Note whether the command line that is about to run starts with the range `'<,'>` (or its alias `*`); `:Terminal send selection` uses the Visual marks only then, and only when no offset follows them (`'<,'>+1` is a plain range). Nothing is stored but that yes/no, and only until the command has run. | `commands` |

Without a group, buffer-local in a window of the plugin: `BufWipeout` (cheatsheet, repository
panel) and `BufLeave` (overview) close or forget that window.

The `terminal.status` autocommands exist only while status export is on and at least one exporter
fits the environment (inside tmux or WezTerm, `status.export`); otherwise the group stays empty.

### Events this plugin fires

Any number of plugins can listen (`User` autocommands); nothing has to be registered. A listener that raises is reported by Neovim itself and does not change what `send` or `run` return.

| Event (`User`) | When | `ev.data` |
|---|---|---|
| `TerminalCommandPost` | A command was started in a terminal: a line typed **and executed** (`send` with `newline`, text ending in a line ending, `run` without `direct`) or a `direct` job. Text typed without Enter fires nothing. | `{ name, backend, command, direct }` |
| `TerminalExitPost` | A `direct` job ended. Only native terminals report an exit code; a multiplexer pane outlives Neovim and fires nothing. | `{ name, backend, command, exit_code }` |

`command` is the text as typed (the argv joined with spaces for a `direct` job): for reading, not for running again. A command log such as cmdlog.nvim can follow these two events; terminal.nvim keeps no log of its own.

