# Configuration

Every `setup()` option and its default (`lua/terminal/config/DEFAULTS.lua` is the source).
A key that is unknown, or has the wrong type, is reported once and ignored; a value outside
a closed set (`layout`, `pin.layout`, `backend`, `cwd`, `on_exit`, `float.title_pos`,
`sessions.commands`) or outside its range
(see the comments below: sizes above 0, `winblend` 0..100, a border style name (`none`, `single`,
`double`, `rounded`, `solid`, `shadow`, and `bold` where Neovim knows it, as 0.11.6 and 0.12 do) or a list of 1, 2, 4 or 8
pieces that `nvim_open_win` takes (each an empty or one-cell character without control characters,
or `{ char, hl_group }`; a corner set wherever both of its edges are), a `signcolumn`
value ('signcolumn' itself takes `auto:N-M` only with N below M), whole numbers where cells or bytes
are counted, non-empty names) falls back to its default. A section whose every key was dropped keeps
all its defaults. `:checkhealth terminal` lists what the last `setup()` reported.
`status.export = true` and `navigate.handoff = true` are read as `"auto"`.

```lua
require("terminal").setup({
  -- Where terminals live: "auto" | "native" | "wezterm" | "tmux". "auto" and "native" are
  -- Neovim's own :terminal windows (also inside WezTerm/tmux); a multiplexer backend is chosen
  -- explicitly. "wezterm" / "tmux" open terminals as panes (docs/backends.md); an unavailable backend
  -- falls back to native with a notice that says why.
  backend = "auto",
  -- "float" | "split" | "vsplit" | "tab"
  layout = "float",

  float = {
    width = 0.8,            -- fraction of the editor (0 < x <= 1) or absolute columns (> 1)
    height = 0.8,           -- fraction or absolute lines
    border = "rounded",     -- none | single | double | rounded | solid | shadow | bold (0.11.6+), or a
                            -- list of 1, 2, 4 or 8 pieces, each "c" or { "c", "HlGroup" }
                            -- (:h nvim_open_win()); "none" removes it
    title = true,           -- show the terminal's name (`default_name`, "main" unless set; or `run`'s `title`) in a bordered float
    title_pos = "center",   -- "left" | "center" | "right"
    winblend = 0,           -- 0 opaque .. 100 transparent
    zindex = 50,
  },
  -- The bar with the name and the numbers of the project's terminals (see "The bar" in commands.md).
  -- With it `float.title_pos` has no say; `float.title = false` leaves the name out.
  tabs = {
    enable = true,
    float = true,           -- in the frame of a float
    winbar = true,          -- in the winbar of a split, vsplit and tab (a winbar the window has stays)
    show_name = true,
    show_hints = true,      -- "+ ?"; false also shows no number while there is only one terminal
    symbols = {             -- at most 4 cells each
      active_left = "[",
      active_right = "]",
      output = "*",         -- printed something since you left it
      exited = "x",         -- its job has ended
      pane = "^",           -- a pane of tmux or WezTerm
      new = "+",
      overview = "?",
      left = "‹",           -- there are more on this side
      right = "›",
      ellipsis = "…",
    },
  },
  split = {
    size = 0.3,             -- fraction of the editor or absolute cells
  },

  -- Where a new terminal starts: "project" (git root of the buffer, else the cwd),
  -- "buffer" (directory of the buffer), "cwd".
  cwd = "project",
  -- "" = the 'shell' option; or a string / argv list. If it is a list and its program, as a full path,
  -- equals the 'shell' option, Neovim closes the terminal itself after a clean `exit`, so no other
  -- terminal takes its window; a string avoids that.
  shell = "",
  env = {},                 -- extra environment variables, e.g. { FOO = "1" }, for every terminal;
                            -- for a single one: terminal.run(argv, { direct = true, env = { ... } })

  -- Native terminals get $NVIM_ASK, the path of lib.nvim's `bin/nvim-ask`: a git hook or
  -- script in the terminal asks this Neovim with a dialog. See ask.md.
  ask = {
    enable = true,
  },

  start_insert = true,      -- enter terminal mode when a terminal gets focus through the API
  -- What happens when the job ends: "close" (remove window and buffer),
  -- "close_on_success" (only for exit code 0; failures stay readable), "keep".
  on_exit = "close",
  default_name = "main",    -- the terminal with number 1; open() uses it without a name or count

  window_options = {        -- applied to every terminal window on TermOpen (and shown again from or in a float)
    enable = true,
    number = false,
    relativenumber = false,
    signcolumn = "no",      -- yes | no | auto | number | yes:N | auto:N | auto:N-M (digits 1-9, N below M)
    spell = false,
    cursorline = false,
  },

  kitty = {                 -- only inside Kitty: snug padding while editing, restored on exit
    enable = true,
    enter_padding = 0,
    enter_margin = 0,
    leave_padding = 20,
    leave_margin = 10,
  },

  auto_insert = {           -- enter Insert mode in every terminal buffer on these events
    enable = false,
    events = { "TermOpen" },  -- unknown event names are reported and dropped
  },

  run = { name = "run" },   -- terminal used by `run` and `send` when no name is given

  -- Tell the terminal around Neovim what it is doing (see status.md).
  status = {
    enable = true,
    export = "auto",        -- "auto" | "tmux" | "wezterm" | { "tmux", "wezterm" } | false
    debounce_ms = 80,
    max_bytes = 1024,       -- the dataset is shortened, then refused, above this
    timeout_ms = 2000,      -- how long the tmux exporter waits for tmux before it gives up
  },

  -- The multiplexer programs are separate processes: how long a call may take before it counts as
  -- hung. toggle and open wait for the answers, and so does a send that opens the pane or has
  -- `focus = true`. The limit is per process, and such a call can start more than one (the question
  -- for the pane, then the call that focuses it), so a hung multiplexer can block the editor for a
  -- multiple of it. A send to a pane the plugin knows waits for nothing: it asks and types in the
  -- background, each process with the same limit.
  multiplexer = {
    timeout_ms = 3000,
  },

  -- The read-only view of a pane (:Terminal adopt).
  adopt = {
    refresh_ms = 1000,      -- pause between two refreshes (50 and up)
  },

  -- :Terminal pin
  pin = {
    layout = "vsplit",      -- layout of the new pane when --layout is not given
  },

  -- sessions.nvim: a session saves its terminals' definitions beside it and reopens them hidden
  -- (see sessions.md). No process survives.
  sessions = {
    enable = true,
    commands = "ask",       -- saved `run` commands: "ask" once | "run" them | "never" (plain shells)
  },

  -- `:Terminal cheat`: a cheatsheet for the shell the terminal runs (see cheatsheet.md).
  cheatsheet = {
    shell = "",             -- force a sheet ("bash", "powershell", ...); "" detects it
    dir = "",               -- folder of <shell>.md files, searched before the built-in sheets
    shells = {},            -- { fish = "~/notes/fish.md" }: a file for one shell
  },

  -- Keymaps are named actions. A string moves one, a list binds several keys, false drops
  -- it, preset = false binds nothing at all.
  keymaps = {
    preset = true,
    toggle = "<A-h>",                      -- normal and terminal mode; a count picks terminal N (1 is main)
    normal_mode = { "<Esc>" },             -- terminal mode: leave to Terminal-Normal (<C-c> stays the shell's interrupt)
    copy_buffer = "<C-S-c>",               -- terminal mode: copy the whole terminal buffer to the clipboard;
                                           -- Windows Terminal keeps that key, so set another there ("<A-y>")
    clear = false,                         -- terminal mode: type cls / clear (off: <C-l> clears in the shell)
    window_left = "<C-h>",                 -- terminal mode: window navigation
    window_down = "<C-j>",
    window_up = "<C-k>",
    window_right = false,                  -- off: <C-l> stays the shell's own clear-screen
    nav_left = false,                      -- normal mode, with count; off: bind to the keys you use
    nav_down = false,
    nav_up = false,
    nav_right = false,
    cheatsheet = false,                    -- terminal and normal mode: open the cheatsheet; e.g. "<A-c>"

    -- Between the terminals of a project: only in the terminals of this plugin, terminal and normal mode.
    -- `new` is also bound in Normal mode everywhere else, unless a map is on its key there already.
    new = "<A-+>",                         -- a new terminal (in a terminal: in this window)
    next = "<A-n>",                        -- the terminal with the next number
    prev = "<A-p>",
    ["goto"] = "<A-%d>",                   -- one key each for terminal 1 to 9: %d is the digit
    overview = "<A-?>",                    -- the terminals of the project; a key that is on an action above
                                           -- (cheatsheet = "<A-?>") stays there, the overview says so

    -- The same terminals, one mode only: plain keys in Normal mode, where they cover `+`, `-` and `?`.
    tab_new = "+",
    tab_close = "-",                       -- asks first while something runs
    tab_help = "?",                        -- the cheatsheet
    tab_new_named = "<C-+>",               -- asks for the name
    tab_help_insert = { "<C-?>", "<C-S-/>", "<C-S-ß>" }, -- terminal mode: the cheatsheet
  },

  -- The keys of the `:Terminal repos` float (see repos.md), named actions like `keymaps`: a string
  -- moves one, a list binds several keys, false drops it, preset = false binds none.
  repos = {
    refresh_ms = 15000,        -- how often the open float redraws itself (from 50); read when it opens
    local_interval_ms = 5000,  -- smallest time between two `git status` runs of one repository
    ci_interval_ms = 60000,    -- smallest time between two `gh` queries of one repository
    timeout_ms = 15000,        -- how long one `git` or `gh` process may run before it is stopped
    keymaps = {
      preset = true,
      refresh = "r",                       -- ask git and gh again now
      copy = "y",                          -- copy the approval command of the line
      open = "<CR>",                       -- open the newest CI run in the browser
      close = { "q", "<Esc>" },
    },
  },

  -- Moving between windows past Neovim's edge (see navigation.md).
  navigate = {
    handoff = "auto",       -- "auto" | "tmux" | "wezterm" | { "wezterm" } | false
    timeout_ms = 2000,      -- how long the hand-off command may run before it is stopped
  },

  -- "Terminal here" on a file or folder of a tree view (the own tree of filetree.nvim reads it
  -- from lib.nvim's registry): the terminal of the node's folder, see commands.md. true: in the
  -- tree's menu and action list. { key = "<leader>t" }: on that key in the tree buffer as well
  -- (a string or a list of keys). false: not offered.
  tree = true,

  commands = true,          -- register :Terminal
})
```

`setup()` may run again; options are replaced and existing terminals stay.

## Window borders

The border of a floating terminal is `float.border` above. The cheatsheet and the repository panel have a rounded border
until `'winborder'` (Neovim 0.11) is set; then they get that one.
