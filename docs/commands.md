# Commands (`:Terminal`)

One compound command, `:Terminal <action> [args] [flags]`, with `<Tab>` completion.

| Command | Does |
|---|---|
| `:Terminal` | Toggle the terminal in use, like `<A-h>` (see [Numbers](#numbers)). |
| `:Terminal toggle [name] [--layout=] [--dir=]` | Focus when visible elsewhere, hide when focused, show when hidden, create when missing. |
| `:Terminal open [name] [--layout=] [--dir=]` | Show and focus; create when needed. |
| `:Terminal new [name] [--layout=] [--dir=]` | Start a terminal with the next free number, like `<A-+>`, and with a name if one is given (see [Switching in one window](#switching-in-one-window)). |
| `:Terminal rename <name>` | Give the terminal you are in another name (see [Renaming](#renaming)). |
| `:Terminal next`, `:Terminal prev` | Go to the terminal with the next / previous number, like `<A-n>` / `<A-p>`. |
| `:Terminal overview` | The project's terminals with their state in a small window, like `<A-?>` (see [The overview](#the-overview)). |
| `:Terminal hide [name]` | Close the window; the job keeps running. Without a name: the terminal you are in, else `main`. |
| `:Terminal close [name]` | Stop the job and remove the terminal. The one used before it appears in the same window; with the last one the window closes. Without a name: the terminal you are in, else `main`. |
| `:Terminal pin [name] [--backend=tmux\|wezterm] [--layout=]` | Restart a native terminal as a pane of tmux/WezTerm so it outlives Neovim (see below). |
| `:Terminal adopt [name]` | Show a tmux/WezTerm terminal's screen in a read-only buffer. |
| `:Terminal output [name]` | Open what a native terminal printed, also after its command ended, in the reading copy of casedesk.nvim (`:Log view`: filter, jumps, spotlights). Needs casedesk.nvim; without it the command says so. |
| `:Terminal list` | Pick one of this project's terminals: open it, close it (`<C-x>`) or send it a line (`<C-s>`, Enter included); see "Picker" below. |
| `:Terminal repos` | Float with one line per repository of the open terminals: local state and CI of the newest push (green, red, running, queued, waiting for approval); see [repos.md](repos.md). |
| `:Terminal cheat [shell]` | Cheatsheet of the shell this terminal runs, one section at a time; see [cheatsheet.md](cheatsheet.md). |
| `:Terminal send line [name] [--exec] [--dir=]` | Type the current line. |
| `:'<,'>Terminal send selection [name] [--exec] [--dir=]` | Type the selection (see below). |
| `:Terminal send file [name] [--exec] [--dir=]` | Type the whole buffer. |
| `:Terminal run [--name=] [--layout=] [--dir=] [--direct] <command...>` | Run a command (see below). |

`name` defaults to the configured `default_name` (`main`; for `toggle` to the terminal in use, for
`send` and `run` to `run.name`, `run`); `3`
is the terminal with number 3, like `3<A-h>`, unless a terminal is called "3". `--layout=` is `float`, `split`, `vsplit` or `tab`. `--dir=` is a directory, as
`target.dir` of the Lua API: the terminal belongs to the project of that directory, starts there when
it is new, and without a name it is named after the folder (`docs/api/`). `~` and `$VAR` are
expanded; what is not a directory is refused before anything opens.

`<Tab>` completes `name` from the terminals that are open in this project, read when you press the
key. `hide`, `close`, `pin` and `adopt` offer only those; `toggle`, `open`, `send`, `output` and `--name=`
also offer `default_name`, `run.name` and the counts 1 to 9, and accept any other name (a name that
is not open is reported by the command).

## Numbers

Every terminal has a number in its project. The default terminal (`main`) is always 1; any other,
named ones (`run`, `api`, `docs/`) included, gets the smallest free number from 2 up when it is
started. Nobody moves up when a terminal is closed: its number is free and the next new terminal gets
it. A saved session keeps the numbers.

- `3<A-h>`, `:Terminal toggle 3` and `toggle({ count = 3 })` mean the terminal with number 3,
  whatever its name, and start one when there is none. If its job has ended and the window was kept,
  its output is shown; `open` starts a new shell in its place.
- **`1<A-h>` is `main`.** Earlier versions opened a separate terminal called "1" beside it. One that
  comes from an old session (or `open({ name = "1" })`) keeps its name and gets a free number.
- `<A-h>` without a count (`:Terminal`, `toggle()`) is about the terminal **in use**: in a terminal it
  hides exactly that one, elsewhere it brings back the one of this project that had the cursor last.
  When none has had it yet (after a restored session, or with `focus = false`), it takes the running one
  with the lowest number, and it starts `main` when none runs. `next` and `prev` outside of a terminal
  pick the same way. The commands `:Terminal hide` and `close` without a name mean the terminal you are in, and
  `main` elsewhere. The functions (`open`, `send`, `run`, `hide`, `close`) without a name mean `main` or
  the run terminal as before, so scripts do not change.
- With the cursor in a terminal, that terminal's project is the one a call is about, also after `:cd`
  into another.

## Switching in one window

With the cursor in a terminal, going to another one of the same project swaps what this window shows:
the window stays open where it is, nothing flickers and the other terminal keeps running, hidden.

| Key (in a terminal of this plugin) | Command | Lua | Does |
|---|---|---|---|
| `<A-+>` | `:Terminal new` | `new()` | start one with the smallest free number |
| `<A-n>` / `<A-p>` | `:Terminal next` / `prev` | `next()` / `prev()` | the next / previous number, round the ends |
| `<A-1>` … `<A-9>` | | `switch(3)` | the terminal with that number; says so when there is none |
| `3<A-h>` | `:Terminal toggle 3` | `toggle({ count = 3 })` | the same, and starts it when there is none |
| | `:Terminal open build` | `open({ name = "build" })` | the same by name |

- **A window of its own** is what you get when you name a layout (`:Terminal open 3 --layout=vsplit`),
  when the cursor is not in a terminal, for `run` with `direct`, and for a terminal of another project.
  A terminal that is on the screen already gets the focus instead of a second window.
- **When the terminal in a window is closed or its shell ends**, the one of the project that was used
  before it appears there, and the last one closes the window. Nothing comes up when the closed one
  was hidden, when the others are on the screen already, after `pin`, and when a `run` with `direct`
  that opened its own window ends.
- The mode stays when another one appears like that: terminal mode goes on, normal mode does too.
- A pane of tmux or WezTerm cannot be shown in a Neovim window: its number gives it the focus, and
  `next` / `prev` leave it out.
- The size and place of a float stay as they are, unless a `run` with `float` has its own.

The keys exist only in the terminals of this plugin, except `<A-+>` (`new`), which also works in
Normal mode everywhere else: a file has it too, unless something is mapped on it there when `setup()`
runs. In the terminals they take `<A-n>`, `<A-p>` and Alt with a digit from the shell (bash and zsh:
history search, a count for the next command); `keymaps = { next = false, prev = false, ["goto"] = false }`
gives them back.

In Normal mode of a terminal plain keys do the most common things: `+` starts one, `-` closes this one (it asks while
something runs), `?` opens the cheatsheet ([all keys](BINDINGS.md#in-the-terminals-of-this-plugin)).

### Renaming

`:Terminal rename <name>`, or `terminal.rename(target, name)`, changes the name; the number, the window and what runs in
the terminal stay. It is refused, with the reason, for:

- a name another terminal of the project has;
- `main` (`default_name`), which is always terminal 1, in both directions;
- a number other than its own: `3` is the terminal with number 3 (`:Terminal new 3` starts it with that number);
- a pane of tmux or WezTerm: the name is a mark on the pane by which another Neovim finds it.

The number is not for moving: it is the key that goes to the terminal (`<A-3>`), so it stays with it for as long as
it lives.

## The bar

Every terminal window says which terminals the project has:

```
╭─ api ──────────────────────── 1  [2]  3*  4x  + ? ─╮
```

| Sign | Means |
|---|---|
| `[2]` | the terminal in this window |
| `3*` | printed something since you left it; gone once it is on the screen again |
| `4x` | its job has ended and the terminal stayed (`on_exit = "keep"`, `run` with `direct`) |
| `5^` | a pane of tmux or WezTerm ([Pin and adopt](#pin-and-adopt)) |
| `+` | `<A-+>` starts another one |
| `?` | `<A-?>` shows them all ([The overview](#the-overview)) |

A float has it in its frame, a split, vsplit or tab in the winbar, where the numbers, `+` and `?` can
be clicked (Neovim reports no clicks in a frame). A float whose frame has no line at the top
(`border = "none"` or `"shadow"`) has it in its winbar too. A single terminal shows `1  + ?`.

In a narrow window `+ ?` goes first, then the name is shortened, then the numbers far from the
active one (`mai… ‹ 4 [5] 6* ›`) until it stands beside the name alone (`mai… [5]`). A window too
narrow for both drops the name, and at last only `[5]` is left.

What a terminal still had to draw in the tenth of a second after you left it does not count as new, and
neither does the first prompt of a shell that nobody has seen yet. A program that redraws by itself
(a clock, `top`) prints all the time and gets its `*` at once.

A window with a winbar of its own keeps it. Signs, parts and the whole bar are set under `tabs`
([configuration.md](configuration.md)); the colours are the highlight groups `TerminalBarName`,
`TerminalBarNumber`, `TerminalBarActive`, `TerminalBarOutput`, `TerminalBarExited`,
`TerminalBarPane` and `TerminalBarHint`, linked to groups every colour scheme has.

## The overview

`<A-?>` in a terminal, or `:Terminal overview` anywhere, lists the terminals of the project:

```
╭─ Terminals · projekt ───────────────────╮
│   1  main   running                     │
│  [2] api    running      ~/projekt/api  │
│   3  run    new output   cargo test     │
│                                         │
│  1-9 go to   + new   x close   q quit   │
│  Alt-h  hide this one                   │
│  Alt-+  new one                         │
│  in a terminal only:                    │
│  Alt-n / Alt-p  next / previous         │
│  Alt-1 … Alt-9  go to that number       │
│  Alt-?  open or close this              │
│  :Terminal cheat  shell cheatsheet      │
╰─────────────────────────────────────────╯
```

A digit, or `<CR>` on its line, goes to a terminal in the window you came from. `x` closes the one on the
line, `+` starts one, `q`, `<Esc>` or `<A-?>` goes back. The keys below come from your settings (one that is
off or that another action has is not listed), and those for `toggle`, `new`, `next`, `prev` and `overview`
work in the overview too. The keys under `in a terminal only:` are bound in the terminals (and in the
overview), not in other windows. Below them is the way to the shell's [cheatsheet](cheatsheet.md): the
`cheatsheet` key when you set one, else `:Terminal cheat`. A line about a key that another action has, when
there is one, comes last. It keeps up with the terminals while it is open: the cursor stays on its terminal,
and when that one ends elsewhere it goes to the blank line below, so `x` never closes one that moved up.

All of them mean the project the overview shows, and a click in a winbar the project of that window,
also after `:cd` into another project where a terminal has the same name.

`:Terminal list` stays the picker for many terminals: it filters, shows a preview and sends a line.

## Pin and adopt

`pin` takes `--layout=` like `open`; the default is `vsplit` (a pane to the right), and `float` also gives a pane to the right.

`pin` is **not** a transfer: a process cannot move between a Neovim `:terminal` and a pane. The
native terminal is closed and the same command (and directory) is started again in a pane of tmux
or WezTerm, under the same name; output and shell history of the old one are gone. The old job ends
**before** the pane starts (a server or watcher must not run twice at once). What the multiplexer is
known to refuse — `env` is set, which a pane cannot take — and a multiplexer that does not answer are
checked first, so such a pin changes nothing; if the pane cannot be started anyway (no room, a CLI error
after it answered), a native terminal is started again so you keep one (a new one: the old output is
gone either way; a `run` with `direct` comes back with its `close`, `title`, `float` and `session`)
and the message says whether that worked. From
then on `toggle`, `send`, `close` act on the pane. The backend is tmux inside tmux, else WezTerm.

`adopt` shows a pane's screen (`wezterm cli get-text` / `tmux capture-pane -p`) in a read-only
buffer named `terminal://<backend>/<pane>/<name>`. It is a *view*: it refreshes once a second
while visible (the first picture is taken at once, the refreshes do not block the editor) and says so
when the pane is gone. A refresh that fails for another reason (a timeout, a multiplexer that is not reachable)
keeps the last picture with a note below it and is tried again after 2, 4, 8 and 16 seconds (`adopt.refresh_ms`
doubled each time, at most 30 s); after five failures in a row the view ends and says so. The view only reads the pane: any number
of Neovims can show the same one. Control characters in the text are replaced.

## What `send selection` sends

The selection is what you selected: a **characterwise** selection (`v`) sends exactly those
characters, a **blockwise** one (`CTRL-V`) the block (one line per row; made with `$`, every row to
its own end), a **linewise** one (`V`) or a plain range (`:2,3Terminal send selection`) whole lines.
A selection that spans several lines needs `--exec` (see below).

The selection is only used when the command line that runs the command starts with the range
`'<,'>` (or its alias `*`): `:` pressed in Visual mode, `:'<,'>Terminal send selection` typed by
hand, or a mapping whose right-hand side starts with `:` and keeps that range
(`xnoremap <leader>ts :Terminal send selection<CR>`). A mapping that starts with `:<C-u>` throws the
range away: write `:<C-u>'<,'>Terminal send selection<CR>`, or the cursor line is sent. A linewise
selection, a numeric range (`:2,3Terminal send selection`, also when it covers the lines of an older
selection), a range with an offset behind the marks (`'<,'>+1`) and a call without a command line
(a `<Cmd>` mapping, `vim.cmd()` from Lua) send whole lines. Under `virtualedit` a yank pads the rows
of a block with blanks; the text sent ends at the last character of each row.

## Typing versus executing

`send` only **types**: the text appears at the prompt. `--exec` adds the Enter key.
This is deliberate — a selection that contains a line break would otherwise run each line.
Without `--exec` a line with a control character other than a Tab (a CR, `^O`, a NUL byte) is not
sent: typed into a shell it could run the line. The CR that ends a CRLF line is always left out.

## `run`

- `:Terminal run npm test` types the line exactly as given into the `run` terminal and
  presses Enter. It is your text.
- From Lua, `require("terminal").run({ "git", "commit", "-m", msg })` takes an **argv list**
  and quotes every word for the terminal's shell (POSIX, PowerShell or cmd.exe), so a
  message with spaces, quotes or `$(...)` stays data. A word with any control character —
  a line break, NUL, ESC, **TAB** — is refused: a line break ends the command line, and a TAB makes
  the shell's line editor complete inside the quotes and close them. Two shells refuse a little
  more: `cmd.exe` a word containing `%` (it cannot quote one), PowerShell a word containing a double
  quote, a word with white space that ends in a backslash, the empty word and the word `--%`
  (Windows PowerShell 5.1 and `pwsh` before 7.3 would hand the program the first two split, cut or
  swallowing the next argument; the empty word is dropped by them as well, and `--%` by every
  version, so every argument after it would move up one place: no single quoting is right): pass
  such a word with
  `direct = true`. In POSIX shells and `fish` the first word, the program, stays bare only when it
  is a plain program name (letters, digits, `_ / . + -`) that is no reserved word; anything else is
  quoted, because a bare `NAME=value` in that place would be read as an environment assignment and
  a bare `time` or `if` as syntax. PowerShell does the same for its keywords and for a program word
  that reads as a number (`& 'if' x`), and `cmd.exe` quotes a program word with a `/` or `,` or a
  leading `@`. The words are **data**: a PowerShell script or cmdlet that takes `-Name:Value` gets that
  word as one string, so write the parameter and its value as two words (`-Name`, `Value`). A list
  with a hole (`nil` between two words) is refused, not shortened. The shells covered are POSIX
  (`sh`, `bash`, `zsh`), `fish`, PowerShell and `cmd.exe`; any other shell (`nu`, `csh`, ...) is quoted
  as POSIX, which is a guess for it. In a **tmux or WezTerm pane** the shell is the
  multiplexer's default, which Neovim cannot see: set `shell` (e.g. `shell = "pwsh"`) and the words
  are quoted for it; without it only words made of letters, digits and `. _ / : -` are accepted
  (they mean the same in every shell, except a word that starts with a dash and holds a `:` or a
  `.`, which PowerShell splits) and anything else is refused with that hint. One difference stays
  that cannot be told from the pane: a program word with a `/` is a path to POSIX shells and
  PowerShell but a switch to `cmd.exe`; name `shell` when the pane runs `cmd.exe`.
- `--direct` starts the command as the job itself (no shell in between; under tmux a one-word argv is run as a
  program, not read as a shell line). The terminal stays
  after it ends, an earlier terminal of the same name is replaced (one that Neovim will not let go
  makes the call fail with `cannot replace the earlier one: <reason>`, and it stays), and from Lua
  `on_exit(code)` reports the exit code: `run({ "make" }, { direct = true, on_exit = fn })`.
  The words after `--direct` are the argv.
- A `run` without `--direct` is refused while a `--direct` command is still running in the terminal of that name
  (without `--name=` both use `run.name`): there is no shell in it, the line would be input of the program.
  Give one of them a `--name=`, or type into the program on purpose with `send`. Once the command has ended, `run` starts
  a shell under the name as usual. A tmux or WezTerm pane does not report the end of its command: there it
  counts as running while the pane exists.
- Put `--` before a command that has dashed words of its own: `:Terminal run -- git log --oneline`.
  Everything after the flags (or after the `--`) is passed on verbatim.
- `send` with several lines needs `--exec` (typing a line break presses Enter, so each line would run; on Windows it is sent as CR, the Enter of a shell there);
  a single line is just typed.

## Lua API

```lua
local terminal = require("terminal")
terminal.toggle({ name = "build", layout = "vsplit" })
terminal.open({ count = 3, focus = false })
terminal.open({ dir = "docs/api" })  -- the terminal of that folder, see "A directory per call"
terminal.new()           -- the next free number; { name =, layout =, dir =, focus = } as for `open`
terminal.new_named()     -- asks for the name first
terminal.close_here()    -- the terminal the cursor is in; asks while something runs in it
terminal.rename(nil, "logs")  -- the terminal the cursor is in; or a target as for `open`, see "Renaming"
terminal.next(); terminal.prev(); terminal.switch(3)  -- see "Switching in one window"
terminal.overview()      -- opens or closes the overview
terminal.hide(); terminal.close({ name = "build" })
terminal.list()          -- this project's terminals (each has a `number`); list(true) for all
terminal.names()         -- their names, straight from the registry (no multiplexer is asked)
terminal.send("ls", { newline = true, name = "repl" })
terminal.run({ "git", "status" })
terminal.status()        -- { ready, backend, terminals }
terminal.pick()          -- the `:Terminal list` picker; false when there is no terminal
terminal.cheatsheet()    -- the `:Terminal cheat` window; { shell = "bash" } forces a sheet
terminal.summary()       -- { count, visible, current } for a statusline (registry only)
terminal.navigate("h", 2)  -- window left x2; at the edge the multiplexer takes over
terminal.teardown()      -- { views, closed, failed }: see below
```

`teardown()` takes down what the plugin started: `adopt` views (timer stopped, buffer wiped), native
terminals (job stopped, windows and buffer removed) and the status export (what was published to tmux is
removed, and the export stays off until the next `setup()`). Terminals in a multiplexer pane stay on purpose, and so do keymaps, commands and autocommands
(`setup()` replaces them). Calling it twice, or before `setup()`, is harmless. Nothing calls it for you:
at exit Neovim ends the jobs itself, and `setup()` called again keeps the terminals.

Every function returns `nil, err` (or `false, err`) instead of raising. Only a programmer error
raises: `navigate` with a direction that is not `h`, `j`, `k` or `l`, or with a count that is not a
number from 0 up.

- `open`, `new`, `rename`, `close_here`, `switch`, `next`, `prev`, `overview`, `toggle`, `send`, `run`, `pin` and `adopt` also **show** the failure to the user.
- `hide` and `close` only **answer**: `false, "no terminal 'build' in this project"` when there is
  none, or `false, "...cannot close the window: E565: ..."` when Neovim refuses to close the window
  (`winfixbuf`, a text lock, the command-line window) -- or `"...cannot delete the buffer: E565: ..."`
  for a hidden terminal -- without a message, so a script can probe with them. Neovim is asked before
  anything is stopped: a refused terminal is still running, still registered and can be closed again
  later. The `:Terminal hide|close` command shows the reason.
- A target must be a table with a non-empty string `name`, a `layout` of `float`, `split`, `vsplit`
  or `tab`, a boolean `focus`, a `dir` that is a directory on disk (see
  [A directory per call](#a-directory-per-call)), and a `count` that is a number from 1 to 9999 (a fraction is cut off: `3.9`
  is terminal `"3"`; `0` or `nil` mean the default terminal; `count` is ignored when `name` is given);
  anything else fails with that reason and starts nothing. For `send` and `run` a `count` of `0` or
  `nil` means the `run.name` terminal.
- The program (first word) of a `run` argv with `direct = true` has to be a non-empty string; every
  word has to be a string without a NUL byte, and an empty word from the second on is data
  (`{ "rg", "", "file" }` searches for the empty pattern). `pin` takes the `layout` of the pane from `float`, `split`, `vsplit` or `tab` and refuses anything
  else before it touches the native terminal.
- The handles that come back (`open`, `list`, `run` with `direct`) are the registry's own records,
  not copies: read them, do not write to them.
- A throwing `on_open` or `on_exit` callback is reported (`run: on_exit failed: ...`) and does not
  take the terminal with it.

## A directory per call

Without `dir` a terminal starts where the [`cwd` option](configuration.md) puts it. A target with
`dir` names the directory itself:

```lua
terminal.open({ dir = "docs/api" })                -- the terminal "docs/api/" of this project
terminal.toggle({ dir = vim.fn.expand("%:p:h") })  -- the terminal of the current file's folder
terminal.run({ "make", "html" }, { dir = "docs" }) -- typed into the terminal of docs/
terminal.open({ dir = "docs", name = "build" })    -- the terminal "build", started in docs/
```

- **A directory is a terminal of its own**, not a `cd` typed into the project's terminal. A typed
  line would need the quoting of whatever shell runs there, would land in whatever program has the
  prompt, and would move a terminal you are working in.
- **Which project:** the git root above the directory; without one, the project the editor is in
  when the directory lies in it, else the directory itself. The terminal is
  listed with the other terminals of that project (`:Terminal list`, `list()`), also when the
  editor is somewhere else at the moment.
- **Which name:** without `name` and `count`, the path of the folder below the project root
  with a slash at the end (`docs/api/`). So two folders of one project never share a terminal, and
  a folder called `main`, `run` or `3` is `main/`, `run/` or `3/`, never the default terminal, the
  run terminal or the terminal of a count. The project root itself has
  no such name: `{ dir = <project root> }` is the default terminal (for `send` and `run`: the
  `run.name` terminal), the one a call without `dir` means. Every spelling of one folder
  (relative, through a link, an 8.3 short name) is the same terminal.
- **When it applies:** the directory is where a *new* terminal starts. A terminal that already
  exists under that name is shown as it is, wherever its shell has gone since.
- `hide`, `close`, `send` and `run` find the terminal the same way. With `direct = true` the job
  starts in `dir`; `cwd`, when given as well, wins.
- A relative `dir` is read from the cwd, `~` is the home directory, and a `$` is a character of
  the name. What is not a directory (a file, a path that does not exist) makes the call fail with
  `target.dir is not a directory: <dir>`; it is never replaced by the cwd.

### "Terminal here" in a tree view

`setup()` registers the action `terminal.here` at `lib.nvim.tree.registry`. A tree that reads the
registry (the own tree of [filetree.nvim](https://github.com/WKDSteve/filetree.nvim), `adapter =
"native"`) offers it on every node that is a file or a folder on disk, in its context menu and its
action list. It runs `open({ dir = ... })` with the folder of the node (a file means the folder it
lies in), so the same node again shows the terminal that is already there. With several nodes
marked it opens the terminal of the first and says so.

```lua
require("terminal").setup({
  tree = { key = "<leader>t" }, -- also on a key in the tree buffer
  -- tree = false,              -- not offered
})
```

Without a tree that reads the registry the entry is never looked at.
`require("terminal.integrations.tree").open_at(path)` does the same for any file or folder.

## Running a TUI from another plugin

`run` with `direct = true` is the entry for a plugin that wants a full-screen program
(lazygit, a REPL, a test watcher) in a terminal window without owning the window code:

```lua
local ok, err, handle = require("terminal").run({ "lazygit", "-p", repo_root }, {
  direct = true,
  name = "lazygit",              -- identity (with the project root); a second call replaces it
  title = "lazygit",             -- float title
  cwd = repo_root,
  float = { width = 0.9, height = 0.9 },
  close = "always",              -- remove window and buffer when the program ends
  session = false,               -- not saved with a sessions.nvim session (see below)
  on_open = function(h)          -- buffer keymaps etc.; h.bufnr, h.job
    vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = h.bufnr })
  end,
  on_exit = function(code) end,
})
```

`close` is `"always"`, `"success"` (only exit code 0, failures stay readable) or `"never"`
(default). `focus = false` keeps the cursor where it was; `start_insert = false` does not enter
terminal mode. Nothing here is lazygit-specific; the argv is the program.

A terminal that stays after its end leaves terminal mode and cannot be put back into it, because the next
key there would delete it with its output. `:Terminal close` or `x` in the overview removes it.

`env = { NAME = "value" }` adds environment variables for the job, on the **native** backend only:
the tmux and WezTerm backends cannot pass them to a pane and refuse such a `run` (`the tmux backend
cannot set environment variables for a pane`). The refusal comes before anything is touched: an
earlier terminal of the same name stays as it was. A plugin that cannot know the backend leaves `env`
out, or retries without it.

`session = false` keeps the terminal out of the [sessions integration](sessions.md): it is not
written beside a saved session, so loading the session never brings it back. Use it when the
terminal only works with what the caller sets up: a restore starts the command again with its name,
layout, directory, `close`, `title` and `float`, but without `env` or `on_open` (a function cannot
be saved). An older terminal.nvim ignores the option.

`title` and `float` belong to the terminal, not only to its first window: hidden and shown again
(`toggle`, `open`), the float has the same title and size.

## Picker

`:Terminal list` (and `require("terminal").pick()`) lists this project's terminals. With the kit of
lib.nvim it is an interactive picker: the words you type filter the list, the preview shows the last
40 lines of a native terminal, `<CR>` opens it, `<C-x>` closes it and refreshes the list, `<C-s>`
asks for a line and sends it with its Enter. A multiplexer pane has no buffer, so its preview only
names the pane (asking the multiplexer on every cursor move would block). Without the kit (an
older lib.nvim, no UI) `vim.ui.select` asks for the terminal and then for the action.

## Statusline

`terminal.summary()` returns `{ count, visible, current }` for the project: the live terminals, how
many are shown in a window, and the name of the one whose buffer is current. It reads the registry only
(no multiplexer is asked, the plugin is not set up by calling it), so a statusline may call it on every
redraw. ui.nvim renders it as the `terminal_count` module (see its `docs/modules.md`).

