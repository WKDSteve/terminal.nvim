---@module 'terminal.config.DEFAULTS'
--- Immutable default configuration for terminal.nvim.
---
--- Single source of truth for every configurable value. `terminal.config`
--- deep-merges user options on top of this table. Never mutate it at runtime.

---@type Terminal.Config
local DEFAULTS = {
  -- Where terminals live. "auto" and "native" are Neovim's own :terminal windows; a multiplexer
  -- backend ("wezterm", "tmux") opens terminals as panes of that multiplexer instead and is
  -- always chosen explicitly. See docs/backends.md. An unavailable backend falls back to native with a
  -- notice that says why.
  backend = "auto",
  layout = "float",

  float = {
    width = 0.8,
    height = 0.8,
    border = "rounded",
    title = true,
    title_pos = "center",
    winblend = 0,
    zindex = 50, -- what `nvim_open_win` uses for a float without one
  },
  split = {
    size = 0.3,
  },

  -- The bar with the name and the numbers of the project's terminals: "main ──── 1  [2]  3*  4x  + ?".
  tabs = {
    enable = true,
    float = true, -- in the frame of a float (its winbar when the frame has no top line)
    winbar = true, -- in the winbar of a split, vsplit and tab; a winbar the window has already stays
    show_name = true,
    show_hints = true, -- what else can be done; also what is shown while there is only one terminal
    symbols = {
      active_left = "[",
      active_right = "]",
      output = "*", -- printed something since you left it
      exited = "x", -- its job has ended
      pane = "^", -- a pane of tmux or WezTerm
      new = "+",
      overview = "?",
      left = "‹", -- there are more on this side
      right = "›",
      ellipsis = "…",
    },
  },

  cwd = "project",
  shell = "",
  env = {},

  -- Programs in a native terminal can ask this Neovim: they get $NVIM_ASK, the path of lib.nvim's
  -- `bin/nvim-ask` (a git hook on Windows has no terminal to ask on otherwise). See docs/ask.md.
  ask = {
    enable = true,
  },

  start_insert = true,
  on_exit = "close",
  default_name = "main",

  window_options = {
    enable = true,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    spell = false,
    cursorline = false,
  },

  kitty = {
    enable = true,
    enter_padding = 0,
    enter_margin = 0,
    leave_padding = 20,
    leave_margin = 10,
  },

  auto_insert = {
    enable = false,
    events = { "TermOpen" },
  },

  run = {
    name = "run",
  },

  -- Publish what this Neovim is doing (mode, file, branch, diagnostics, ...) to the terminal
  -- around it: WezTerm reads it from per-pane user variables.
  status = {
    enable = true,
    -- "auto" (every exporter whose environment signal is present), a name ("wezterm"), a list
    -- of names, or false (none).
    export = "auto",
    -- Events closer together than this (a mode change and a buffer switch, say) publish once.
    debounce_ms = 80,
    -- The dataset is shortened, then refused, above this size.
    max_bytes = 1024,
    -- How long the tmux exporter waits for tmux before it gives up on a publish (a hung tmux is
    -- switched off once, with a notice). Milliseconds.
    timeout_ms = 2000,
  },

  -- The multiplexer programs (`tmux`, `wezterm cli`) are separate processes; this is how long a
  -- call may take before it counts as hung. Milliseconds. toggle/open/send wait for the answer, so
  -- a hung multiplexer blocks the editor for this long, once.
  multiplexer = {
    timeout_ms = 3000,
  },

  -- The read-only view of a multiplexer pane (`:Terminal adopt`).
  adopt = {
    -- Pause between two refreshes, counted from the end of the previous one. Milliseconds.
    refresh_ms = 1000,
  },

  -- `:Terminal pin`: restart a native terminal as a multiplexer pane.
  pin = {
    -- The layout of the new pane when `--layout` is not given: float | split | vsplit | tab.
    layout = "vsplit",
  },

  keymaps = {
    preset = true,
    toggle = "<A-h>",
    -- Only <Esc>: <C-c> stays the shell's own interrupt (it abandons a half-typed line and starts a new
    -- prompt). Add "<C-c>" to this list to have it leave terminal mode instead.
    normal_mode = { "<Esc>" },
    -- Copy the whole terminal buffer (scrollback and screen, trailing blank rows dropped) to the
    -- system clipboard, without leaving terminal mode. <C-S-c>, because plain <C-c> is the shell's
    -- interrupt. It only arrives where the outer terminal passes the key on (kitty keyboard
    -- protocol: WezTerm, kitty, foot, Ghostty); Windows Terminal keeps <C-S-c> for its own copy.
    -- Set another key there (e.g. "<A-y>"), or false to drop it.
    copy_buffer = "<C-S-c>",
    -- Off by default: <C-l> reaches the shell and clears the screen there, like in any terminal.
    -- Set a key to have the plugin type `cls` / `clear` for you instead. Whatever is already typed at
    -- the prompt is dropped first, so the key never runs it.
    clear = false,
    window_left = "<C-h>",
    window_down = "<C-j>",
    window_up = "<C-k>",
    -- Off by default so <C-l> stays the shell's own clear-screen. Set "<C-l>" (or another key)
    -- for a window move to the right from terminal mode.
    window_right = false,
    -- Window navigation from NORMAL mode through terminal.nvim, so it can hand off at the edge.
    -- All off by default (the editor config usually owns <C-h/j/k/l> in normal mode); bind
    -- them here to get `3<C-h>`-style counts plus the hand-off.
    nav_left = false,
    nav_down = false,
    nav_up = false,
    nav_right = false,
    -- Off by default: opens the cheatsheet of the shell the terminal runs (`:Terminal cheat`).
    -- Set a key (e.g. "<A-c>") to have it in terminal and normal mode.
    cheatsheet = false,
    -- Between the terminals of a project. These are set in the terminals of this plugin only (terminal and
    -- normal mode), so a file, and fzf or lazygit in a terminal of another plugin, keep their Alt keys;
    -- `new` alone is bound in Normal mode everywhere else too, unless something is mapped on its key
    -- there. In bash and zsh Alt-N, Alt-P and Alt with a digit have a meaning of their own (history
    -- search, a count for the next command); `false` gives a key back to the shell.
    new = "<A-+>",
    next = "<A-n>",
    prev = "<A-p>",
    -- One key per terminal 1 to 9: `%d` is the digit.
    ["goto"] = "<A-%d>",
    -- The terminals of the project and these keys. A key an action above has already (say
    -- `cheatsheet = "<A-?>"`) stays with that one.
    overview = "<A-?>",
    -- Plain keys in NORMAL mode of a terminal of this plugin (what is typed in terminal mode reaches the
    -- shell). They cover the motions `+` and `-` (first word of the next / previous line) and the backward
    -- search `?` in the scrollback; `false` gives one back.
    tab_new = "+",
    -- Asks first while the command or shell still runs; an ended terminal is closed at once.
    tab_close = "-",
    -- The cheatsheet of the shell this terminal runs (`:Terminal cheat`).
    tab_help = "?",
    -- Asks for a name first. The outer terminal has to pass the key on (kitty keyboard protocol); many use it
    -- to enlarge the font. `:Terminal new <name>` does the same everywhere.
    tab_new_named = "<C-+>",
    -- The cheatsheet from TERMINAL mode. Three spellings of Ctrl-?: as a terminal may report it, and as
    -- the key it sits on (US layout, German layout). Backspace is another key to Neovim, also where the terminal
    -- sends DEL for it.
    tab_help_insert = { "<C-?>", "<C-S-/>", "<C-S-ß>" },
  },

  -- The float of `:Terminal repos`. Its keys are named actions like `keymaps` below: a string moves
  -- one, a list binds several keys, false drops it, preset = false binds none. They hold for the
  -- next time the float opens.
  repos = {
    -- How often the open float redraws itself, milliseconds (from 50 up); read when it opens.
    refresh_ms = 15000,
    -- Smallest time between two `git status` runs of one repository, milliseconds.
    local_interval_ms = 5000,
    -- Smallest time between two `gh` queries of one repository, milliseconds.
    ci_interval_ms = 60000,
    -- How long one `git` or `gh` process may run before it is stopped, milliseconds.
    timeout_ms = 15000,
    keymaps = {
      preset = true,
      -- Ask `git` and `gh` again now.
      refresh = "r",
      -- Copy the approval command of the repository on the line.
      copy = "y",
      -- Open the newest CI run of the line in the browser.
      open = "<CR>",
      close = { "q", "<Esc>" },
    },
  },

  -- Moving between windows past Neovim's edge: when nothing is further in that direction, the
  -- multiplexer around Neovim focuses the neighbouring pane. "auto" asks tmux inside tmux and
  -- WezTerm inside WezTerm; a name, a list of names, or false (never hand off) also work.
  navigate = {
    handoff = "auto",
    -- How long the hand-off command may run before it is stopped. Milliseconds.
    timeout_ms = 2000,
  },

  -- sessions.nvim: the terminals of a session are saved beside it and reopened (hidden) when it is
  -- loaded. Only the definitions: name, layout, directory and the command of a `run` with
  -- `direct`; no process survives. `commands` says what happens to those commands: "ask" (once,
  -- when a session has any), "run" (start them) or "never" (open plain shells instead).
  sessions = {
    enable = true,
    commands = "ask",
  },

  -- `:Terminal cheat`: a cheatsheet for the shell the terminal runs (docs/cheatsheets/<shell>.md,
  -- one section at a time). `shell` forces a sheet ("powershell", "bash", ...; "" = detect it),
  -- `dir` is a folder of `<shell>.md` files searched before the built-in ones, `shells` maps a
  -- shell name to a sheet file.
  cheatsheet = {
    shell = "",
    dir = "",
    shells = {},
  },

  -- "Terminal here" on a node of a tree view (the own tree of filetree.nvim reads it from
  -- lib.nvim's registry): a terminal that starts in the folder of the node. true: in the tree's
  -- menu and action list; { key = "<leader>t" }: on that key in the tree buffer as well; false:
  -- not offered.
  tree = true,

  commands = true,
}

return DEFAULTS
