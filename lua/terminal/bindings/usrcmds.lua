---@module 'terminal.bindings.usrcmds'
--- `:Terminal` -- one compound command, `:Terminal <action> [args] [flags]`, with `<Tab>`
--- completion (`lib.nvim.bindings.usercmd.composer`).
---
---   :Terminal                          toggle the terminal in use (like the toggle key)
---   :Terminal toggle|open [name] [--layout=] [--dir=]
---                                      show / focus (create when missing); `3` is terminal number 3
---   :Terminal new [name] [--layout=] [--dir=]
---                                      start one with the next free number
---   :Terminal rename <name>            another name for the terminal the cursor is in
---   :Terminal next|prev                go to the terminal with the next / previous number
---   :Terminal overview                 the project's terminals and the keys between them
---   :Terminal hide|close [name]
---   :Terminal pin [name] [--backend=] [--layout=]
---                                      restart a native terminal as a tmux / WezTerm pane
---   :Terminal adopt [name]             view a multiplexer pane's screen in a read-only buffer
---   :Terminal list                     pick one of this project's terminals
---   :Terminal repos                    local state and CI of the repositories of the open terminals
---   :Terminal send line|selection|file [name] [--exec] [--dir=]
---   :Terminal run [--name=] [--layout=] [--dir=] [--direct] [--] <command...>
---
--- `--layout=` takes float, split, vsplit or tab; `--backend=` takes tmux or wezterm. `--dir=` is a
--- directory, as `target.dir` of the Lua API: the terminal belongs to its project, starts there
--- when it is new and, without a name, is named after the folder.
---@see lib.nvim.bindings.usercmd.composer

local notify = require("terminal.notify")

local M = {}

local LAYOUTS = require("terminal.backends").LAYOUTS

---@internal
--- The optional terminal-name argument. `desc` is the line the option float shows for it; `kind`
--- is the argument type that completes it: `TERMINAL` offers what is open plus the configured
--- names and the counts and accepts any other name, `TERMINAL_LIVE` offers only what is open. An
--- unknown name is accepted at the prompt either way, the command then says there is none.
---@param desc string
---@param kind "TERMINAL"|"TERMINAL_LIVE"
---@return Lib.UserCmd.Composer.ArgSpec[]
local function name_arg(desc, kind)
  -- `greedy`: a name may hold blanks, so it is the rest of the line, not its first word.
  return { { name = "name", type = kind, optional = true, greedy = true, desc = desc } }
end

---@internal
--- A name that may be new (toggle, open): the terminal is created when missing.
---@type Lib.UserCmd.Composer.ArgSpec[]
local NAME_ARG =
  name_arg("Terminal name, created when missing (default: config default_name)", "TERMINAL")

---@internal
--- Where `send` types to: the `run.name` terminal unless named, created when missing.
---@type Lib.UserCmd.Composer.ArgSpec[]
local SEND_NAME_ARG =
  name_arg("Terminal to send to, created when missing (default: config run.name)", "TERMINAL")

---@internal
--- A terminal that has to exist (hide, close); the command says when there is none.
---@type Lib.UserCmd.Composer.ArgSpec[]
local LIVE_NAME_ARG =
  name_arg("Existing terminal of this project (default: config default_name)", "TERMINAL_LIVE")

---@internal
--- Candidates that start with what is typed.
---@param names string[]
---@param lead string
---@return string[]
local function starting_with(names, lead)
  return vim.tbl_filter(function(name)
    return vim.startswith(name, lead)
  end, names)
end

---@internal
--- Register the argument types for terminal names. Candidates are read when Tab is pressed, from
--- the registry, so a terminal opened a moment ago completes.
---@param composer table `lib.nvim.bindings.usercmd.composer`
---@return nil
local function register_name_types(composer)
  local function accept(raw)
    return true, raw, nil
  end
  composer.register_type("TERMINAL_LIVE", {
    desc = "name of a terminal open in this project",
    validate = accept,
    complete = function(lead)
      return starting_with(require("terminal").names(), lead)
    end,
  })
  composer.register_type("TERMINAL", {
    desc = "terminal name (new or existing); N is the terminal with that number",
    validate = accept,
    complete = function(lead)
      local config = require("terminal.config")
      local names = require("terminal").names()
      for _, name in ipairs({ config.get("default_name"), config.get("run.name") }) do
        names[#names + 1] = name
      end
      for count = 1, 9 do
        names[#names + 1] = tostring(count)
      end
      -- each name once, the open ones first
      local seen, out = {}, {}
      for _, name in ipairs(names) do
        if not seen[name] then
          seen[name] = true
          out[#out + 1] = name
        end
      end
      return starting_with(out, lead)
    end,
  })
end

---@internal
--- The shell argument of `cheat`: the keys that have a sheet right now.
---@param composer table `lib.nvim.bindings.usercmd.composer`
---@return nil
local function register_cheatsheet_type(composer)
  composer.register_type("CHEATSHEET", {
    desc = "shell with a cheatsheet (bash, powershell, common, ...)",
    validate = function(raw)
      return true, raw, nil
    end,
    complete = function(lead)
      local sheets = require("terminal.cheatsheet")
      return starting_with(sheets.names(require("terminal.config").get("cheatsheet")), lead)
    end,
  })
end

---@internal
--- What each layout looks like, for the option float. The table is fixed when the command is
--- registered, but the backend that opens the terminal is not (`backend = "tmux"` / `"wezterm"`,
--- or `native` after a fallback), so every text is true for all of them: Neovim's own windows
--- first, then what a multiplexer does instead (it has no floating pane: `float` is a pane to
--- the right; `tab` is a new tmux window or WezTerm tab).
---@type table<string, string>
local LAYOUT_ENUM_DESC = {
  float = "floating window; a pane to the right in tmux or WezTerm",
  split = "horizontal split below",
  vsplit = "vertical split on the right",
  tab = "tab page; a new window in tmux, a new tab in WezTerm",
}

---@internal
---@type Lib.UserCmd.Composer.FlagSpec[]
local LAYOUT_FLAG = {
  {
    name = "layout",
    type = "STRING",
    enum = LAYOUTS,
    desc = "Window layout of the terminal (default: config layout)",
    enum_desc = LAYOUT_ENUM_DESC,
  },
}

---@internal
--- `--dir=`: the directory of `target.dir`. The composer's DIR type expands `~` and `$VAR` and
--- refuses what is not a directory before the command runs.
---@type Lib.UserCmd.Composer.FlagSpec
local DIR_FLAG = {
  name = "dir",
  type = "DIR",
  desc = "Directory: the terminal starts there, in its project, named after it",
}

---@internal
--- A terminal as it is typed on the command line, as the name and the count of a target: the number is
--- what a person sees, so `3` is the terminal with that number, like `3<A-h>`, unless one is called "3".
---@param word string|nil
---@return string|nil name
---@return integer|nil count
local function name_or_number(word)
  if
    word
    and require("terminal.core.registry").spelled(word)
    and not vim.list_contains(require("terminal").names(), word)
  then
    return nil, tonumber(word)
  end
  return word, nil
end

---@internal
---@param ctx Lib.UserCmd.Composer.Ctx
---@return Terminal.Target
local function target_of(ctx)
  local name, count = name_or_number(ctx.args.name)
  return {
    name = name,
    count = count,
    layout = ctx.flags.layout,
    dir = ctx.flags.dir,
  }
end

---@internal
--- `hide` and `close` without a name in a terminal mean that terminal; elsewhere the default one, as
--- the API does.
---@param ctx table
---@return Terminal.Target
local function target_here(ctx)
  local target = target_of(ctx)
  if target.name == nil and target.count == nil and target.dir == nil then
    target.name = require("terminal").name_here()
  end
  return target
end

---@internal
--- Whether the command line that is running right now has the Visual marks as its range
--- (`'<,'>...`, with modifiers such as `silent` in front of it).
---
--- The command cannot tell by itself: `range.mode` and the `'<`/`'>` marks only say which
--- selection was made *last*, and a range typed by hand after it (`:2,3Terminal ...`) arrives
--- looking the same. Neovim writes `'<,'>` into the command line when `:` is pressed in Visual mode,
--- so the finished line is what shows that the range was meant as the selection. It is read at
--- `CmdlineLeave`, just before the line runs; it is the line that counts, not the command history,
--- which a mapped `:` line never reaches. `<Cmd>` mappings and Lua calls have no command line and
--- so never name the marks.
---
--- The flag is taken by the first command that asks (one line, one answer) and dropped at the end
--- of the event-loop turn, so a Lua call made later cannot pick up an earlier line.
local line_names_marks = false

---@internal
--- Modifiers (`silent`, `keepjumps`, `2verbose` ...) are lower case, a user command is not; so
--- everything in front of the range being lower case, digits, blanks, `:` and `!` means that
--- nothing but modifiers comes first. Neovim files `:silent` typed in Visual mode as
--- `silent:'<,'>cmd`. The range is `'<,'>` or its alias `*` (Neovim's `:*` is `:'<,'>`).
---@param line string
---@return boolean
local function names_marks(line)
  return line:find("^[%l%d%s:!]*'<,'>") ~= nil or line:find("^[%l%d%s:!]*%*") ~= nil
end

---@internal
--- `CmdlineLeave` handler: remember whether the line that is about to run named the marks.
---@return nil
local function note_command_line()
  line_names_marks = not vim.v.event.abort and names_marks(vim.fn.getcmdline())
  if line_names_marks then
    vim.schedule(function()
      line_names_marks = false
    end)
  end
end

---@internal
--- The text of the last blockwise Visual selection, as a yank of it gives. The marks cannot say it:
--- a block made with `$` (every row to its own end) leaves marks that look like any block whose
--- corner sits on a shorter row, and a corner drawn into the empty space past a line (`virtualedit`)
--- is dropped as soon as Visual mode is left. Both are known only in Visual mode itself, so it is
--- entered again with `gv` for the length of the reading and left again; the cursor and the view
--- are put back.
---
--- After `gv` the wanted column of the cursor (`curswant`) is `v:maxcol` exactly when `$` was used.
--- `getregion` knows nothing of that and cuts every row at the column of the cursor, which is past
--- the end of the row it is on and so not the end of the others; a block with `$` is therefore taken
--- row by row, from its left edge (`getregionpos` keeps a multibyte character whole and knows tabs)
--- to the end of THAT row, as a yank of it gives. A row that ends before the left edge has nothing
--- in the block (empty here, a yank pads it with blanks).
---
--- The positions are the marks as they were BEFORE the round trip: `gv` clamps a corner that lies
--- past the text or inside a closed fold (and drops its `virtualedit` padding), and leaving Visual
--- mode writes the clamped positions into the marks. From Visual mode only the wanted column of
--- the cursor is taken, and the marks are written back afterwards. No autocommand runs during
--- the round trip (`ModeChanged` handlers of the user must neither see it nor fail it), and Select
--- mode, which `gv` starts when 'selectmode' has "cmd", is left as well.
---@return string[]|nil rows nil when the selection cannot be had
---@return string|nil err Why
local function block_text()
  local view = vim.fn.winsaveview()
  local from, to = vim.fn.getpos("'<"), vim.fn.getpos("'>")
  local ok, lines = pcall(function()
    vim.cmd("noautocmd silent keepjumps normal! gv")
    if vim.fn.getcurpos()[5] ~= vim.v.maxcol then
      return vim.fn.getregion(from, to, { type = "\22" })
    end
    local out = {}
    for i, row in ipairs(vim.fn.getregionpos(from, to, { type = "\22" })) do
      local start = row[1]
      local line = vim.api.nvim_buf_get_lines(0, start[2] - 1, start[2], false)[1] or ""
      if start[3] == 0 or start[3] > #line then
        -- the row has no character at or after the left edge
        out[i] = ""
      elseif start[4] > 0 then
        -- The left edge cuts a Tab or a wide character in two (`start[4]` cells of it lie left of
        -- the edge): what is inside the block becomes blanks, as `getregion` and a yank do.
        local after = vim.fn.byteidx(line, vim.fn.charidx(line, start[3] - 1) + 1)
        local width = vim.fn.strdisplaywidth(line:sub(1, after))
          - vim.fn.strdisplaywidth(line:sub(1, start[3] - 1))
        out[i] = (" "):rep(math.max(width - start[4], 0)) .. line:sub(after + 1)
      else
        out[i] = line:sub(start[3])
      end
    end
    return out
  end)
  if vim.fn.mode():find("^[vVsS\22\19]") then
    pcall(function()
      vim.cmd("noautocmd silent! normal! \27")
    end)
  end
  pcall(vim.fn.setpos, "'<", from)
  pcall(vim.fn.setpos, "'>", to)
  pcall(vim.fn.winrestview, view)
  if not ok or type(lines) ~= "table" or #lines == 0 then
    return nil, ok and "nothing is selected there" or tostring(lines)
  end
  return lines
end

---@internal
--- The line range an Ex command gets for a mark pair: a closed fold is taken whole, so the range
--- starts at its first line and ends at its last, not at the line the mark is on.
---@param from integer[] `getpos("'<")`
---@param to integer[] `getpos("'>")`
---@return integer line1
---@return integer line2
local function marks_as_range(from, to)
  local first = vim.fn.foldclosed(from[2])
  local last = vim.fn.foldclosedend(to[2])
  return first ~= -1 and first or from[2], last ~= -1 and last or to[2]
end

---@internal
--- The text of a Visual selection that is exactly the range the command was given: the characters
--- of a characterwise selection, the block of a blockwise one (to the end of every row after `$`).
--- nil when the range does not come from a characterwise / blockwise selection: a linewise one, a
--- range typed by hand (`:2,3`, also when it covers the lines of an older selection), or a call
--- without a command line. When the range IS a selection but it cannot be read, the answer is
--- `nil` and the reason: the caller must not fall back to whole lines, which send more than was
--- selected.
---@param range Lib.UserCmd.Composer.RangeInfo
---@return string[]|nil text
---@return string|nil err
local function visual_text(range)
  local named = line_names_marks
  line_names_marks = false
  if not named or (range.mode ~= "v" and range.mode ~= "\22") then
    return nil
  end
  local from, to = vim.fn.getpos("'<"), vim.fn.getpos("'>")
  -- `'<,'>` can be followed by an offset (`'<,'>+1`): only trust the marks for the range they give.
  local line1, line2 = marks_as_range(from, to)
  if line1 ~= range.line1 or line2 ~= range.line2 then
    return nil
  end
  if range.mode == "\22" then
    return block_text()
  end
  local ok, lines = pcall(vim.fn.getregion, from, to, { type = range.mode })
  if not ok or type(lines) ~= "table" or #lines == 0 then
    return nil, ok and "nothing is selected there" or tostring(lines)
  end
  return lines
end

---@internal
--- The lines a `send` route acts on.
---@param what "line"|"selection"|"file"
---@param ctx Lib.UserCmd.Composer.Ctx
---@return string[]|nil lines nil after a warning: the selection could not be read
local function lines_for(what, ctx)
  local buf = vim.api.nvim_get_current_buf()
  if what == "file" then
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  elseif what == "selection" then
    local text, err = visual_text(ctx.range)
    if text then
      return text
    end
    if err then
      notify.warn(
        ("send selection: the selection could not be read (%s); nothing was sent"):format(err)
      )
      return nil
    end
    local first, last = ctx.range.line1, ctx.range.line2
    return vim.api.nvim_buf_get_lines(buf, first - 1, last, false)
  end
  return { vim.api.nvim_get_current_line() }
end

---@internal
---@param what "line"|"selection"|"file"
---@return Lib.UserCmd.Composer.Route
local function send_route(what)
  return {
    path = { "send", what },
    range = what == "selection",
    args = SEND_NAME_ARG,
    flags = {
      {
        name = "exec",
        bool = true,
        desc = what == "line" and "Press Enter after the line so the shell runs it"
          or "Press Enter after the text (required for several lines)",
      },
      DIR_FLAG,
    },
    desc = ("Send the %s to a terminal (typed only; --exec presses Enter)"):format(what),
    run = function(ctx)
      local lines = lines_for(what, ctx)
      if not lines then
        return
      end
      -- The CR of a CRLF line read as `fileformat=unix` is part of its end, not of its text.
      lines = vim.tbl_map(function(line)
        return (line:gsub("\r$", ""))
      end, lines)
      if ctx.flags.exec ~= true then
        for _, line in ipairs(lines) do
          -- Typed into a shell a control character is a key: a CR or ^O runs the line. (A NUL byte of
          -- the buffer arrives here as a line feed.)
          if line:gsub("\t", ""):find("%c") then
            notify.warn(
              "the text has a control character that could run it: add --exec to send it anyway"
            )
            return
          end
        end
      end
      if #lines > 1 and ctx.flags.exec ~= true then
        -- Typing a line break into a shell presses Enter: every line but the last would run.
        notify.warn(
          ("%d lines would be executed one by one: add --exec to run them, or send a single line"):format(
            #lines
          )
        )
        return
      end
      local text = table.concat(lines, "\n")
      local target = target_of(ctx)
      require("terminal").send(text, {
        name = target.name,
        count = target.count,
        newline = ctx.flags.exec == true,
        dir = ctx.flags.dir,
      })
    end,
  }
end

--- Split the raw words of `:Terminal run ...` into the leading flags and the command.
---
--- The words come from the unparsed command line (`ctx.raw.fargs`), so what follows the flags is
--- passed on as it is: a `--` ends the flags and is itself dropped, any later `--word` or a second
--- `--` stays part of the command. The words are the argv of `--direct`; a line for the shell is
--- taken from the unsplit text (`text_from`).
--- `--dir=` is expanded (`~`, `$VAR`) the way the composer's DIR type does it; whether it is a
--- directory is checked by `run` itself.
---@param fargs string[] Words of the command line, starting with the subcommand `run`
---@return Terminal.RunOpts opts # name / layout / dir / direct
---@return string[] command
---@return integer first # Index in `fargs` of the first word of the command
function M.parse_run(fargs)
  local opts = {}
  local i = 2 -- fargs[1] is "run"
  while i <= #fargs do
    local w = fargs[i]
    if w == "--" then
      i = i + 1
      break
    elseif w == "--direct" then
      opts.direct = true
    elseif w:find("^%-%-name=") then
      opts.name = w:sub(8)
    elseif w:find("^%-%-layout=") then
      opts.layout = w:sub(10)
    elseif w:find("^%-%-dir=") then
      opts.dir = require("lib.nvim.cross.fs.expand_path")(w:sub(7))
    else
      break
    end
    i = i + 1
  end
  local command = {}
  for j = i, #fargs do
    command[#command + 1] = fargs[j]
  end
  return opts, command, i
end

---@internal
--- `args`, the unsplit text of a command line, from its word number `first` on. Neovim's words
--- (`<f-args>`) have lost what a shell needs: a run of blanks, and the backslash of `\\` and of
--- `\ `, so `rm a\ b` joined again would name two files. Words end where Neovim ends them: at a blank
--- that no backslash escapes.
---@param args string
---@param first integer
---@return string
function M.text_from(args, first)
  local pos = args:match("^[ \t]*()")
  for _ = 2, first do
    while pos <= #args and not args:find("^[ \t]", pos) do
      pos = pos + (args:find("^\\[\\ \t]", pos) and 2 or 1)
    end
    pos = args:match("^[ \t]*()", pos)
  end
  return args:sub(pos)
end

--- Register the `:Terminal` command.
---@return nil
function M.setup()
  local composer = require("lib.nvim.bindings.usercmd.composer")
  local terminal = require("terminal")
  register_name_types(composer)
  register_cheatsheet_type(composer)
  line_names_marks = false
  local autocmd = require("lib.nvim.bindings.autocmd")
  autocmd.create("CmdlineLeave", note_command_line, {
    group = autocmd.group("terminal.usrcmds", true),
    pattern = ":",
    desc = "terminal.nvim: note whether :Terminal send selection was given the '<,'> range",
  })

  composer.verb("Terminal", {
    desc = "Named terminals of this project",
    -- The command-level range comes from the verb, not from the first route that sets one:
    -- without this `:'<,'>Terminal send selection` fails with E481 (`send line` has none).
    range = true,
    -- A word no argument takes is refused instead of dropped: `list x` must not list.
    strict = true,
    default = function()
      terminal.toggle()
    end,
    routes = {
      {
        path = { "toggle" },
        args = NAME_ARG,
        flags = { LAYOUT_FLAG[1], DIR_FLAG },
        desc = "Toggle a terminal (3 is the toggle key with count 3); without a name the one in use",
        run = function(ctx)
          terminal.toggle(target_of(ctx))
        end,
      },
      {
        path = { "open" },
        args = NAME_ARG,
        flags = { LAYOUT_FLAG[1], DIR_FLAG },
        desc = "Show and focus a terminal, creating it when needed",
        run = function(ctx)
          terminal.open(target_of(ctx))
        end,
      },
      {
        path = { "new" },
        args = {
          {
            name = "name",
            type = "STRING",
            optional = true,
            greedy = true,
            desc = "Its name (default: its number)",
          },
        },
        flags = { LAYOUT_FLAG[1], DIR_FLAG },
        desc = "Start a new terminal with the next free number, with a name if one is given",
        run = function(ctx)
          terminal.new({
            name = ctx.args.name,
            layout = ctx.flags.layout,
            dir = ctx.flags.dir,
          })
        end,
      },
      {
        path = { "rename" },
        args = {
          { name = "name", type = "STRING", greedy = true, desc = "The new name" },
        },
        desc = "Give the terminal you are in another name; its number stays",
        run = function(ctx)
          terminal.rename(nil, ctx.args.name)
        end,
      },
      {
        path = { "next" },
        desc = "Go to the terminal with the next number",
        run = function()
          terminal.next()
        end,
      },
      {
        path = { "prev" },
        desc = "Go to the terminal with the previous number",
        run = function()
          terminal.prev()
        end,
      },
      {
        path = { "overview" },
        desc = "Show the project's terminals: a digit goes to one, x closes, + starts one",
        run = function()
          terminal.overview()
        end,
      },
      {
        path = { "hide" },
        args = LIVE_NAME_ARG,
        desc = "Hide a terminal's window (without a name: the one you are in, else main)",
        run = function(ctx)
          local ok, err = terminal.hide(target_here(ctx))
          if not ok then
            notify.warn(err or "cannot hide")
          end
        end,
      },
      {
        path = { "close" },
        args = LIVE_NAME_ARG,
        desc = "Stop a terminal's job and remove it (without a name: the one you are in, else main)",
        run = function(ctx)
          local ok, err = terminal.close(target_here(ctx))
          if not ok then
            notify.warn(err or "cannot close")
          end
        end,
      },
      {
        path = { "pin" },
        args = name_arg(
          "Native terminal to restart as a pane (default: config default_name)",
          "TERMINAL_LIVE"
        ),
        flags = {
          {
            name = "backend",
            type = "STRING",
            enum = { "tmux", "wezterm" },
            desc = "Multiplexer for the new pane (default: tmux, else wezterm)",
          },
          {
            name = "layout",
            type = "STRING",
            enum = LAYOUTS,
            desc = "Pane layout in the multiplexer (default: vsplit)",
            enum_desc = {
              float = "pane to the right (a pane cannot float)",
              split = "pane below",
              vsplit = "pane to the right",
              tab = "new tab or window",
            },
          },
        },
        desc = "Restart a native terminal as a pane of tmux/WezTerm so it outlives Neovim",
        run = function(ctx)
          local name, count = name_or_number(ctx.args.name)
          terminal.pin(
            { name = name, count = count },
            { backend = ctx.flags.backend, layout = ctx.flags.layout }
          )
        end,
      },
      {
        path = { "adopt" },
        args = name_arg(
          "Multiplexer terminal to view (default: config default_name)",
          "TERMINAL_LIVE"
        ),
        desc = "Show a tmux/WezTerm terminal's screen in a read-only buffer",
        run = function(ctx)
          terminal.adopt(target_of(ctx))
        end,
      },
      {
        path = { "output" },
        args = name_arg(
          "Native terminal whose output to read (default: config default_name)",
          "TERMINAL"
        ),
        desc = "Open what a terminal printed, also after its command ended, in the reading copy (:Log view of casedesk.nvim)",
        run = function(ctx)
          terminal.output(target_of(ctx))
        end,
      },
      {
        path = { "list" },
        desc = "Pick one of this project's terminals: open, close or send a line",
        run = function()
          if not terminal.pick() then
            notify.info("no terminals in this project")
          end
        end,
      },
      {
        path = { "repos" },
        desc = "Show the repositories of the open terminals: local state and CI (green, red, waiting for approval)",
        run = function()
          require("terminal.repos.panel").open()
        end,
      },
      {
        path = { "cheat" },
        args = {
          {
            name = "shell",
            type = "CHEATSHEET",
            optional = true,
            desc = "Sheet to show (default: the shell this terminal runs)",
          },
        },
        desc = "Show the cheatsheet of the shell (]] [[ pages, / searches, <CR> types the line)",
        run = function(ctx)
          terminal.cheatsheet({ shell = ctx.args.shell })
        end,
      },
      send_route("line"),
      send_route("selection"),
      send_route("file"),
      {
        path = { "run" },
        -- The words after the flags are the command, read from the raw line.
        strict = false,
        flags = {
          {
            name = "name",
            type = "TERMINAL",
            desc = "Name of the terminal to use (default: config run.name)",
          },
          {
            name = "direct",
            bool = true,
            desc = "Start the command as the terminal's job, no shell",
          },
          LAYOUT_FLAG[1],
          DIR_FLAG,
        },
        desc = "Run a command (typed as a line; --direct starts it as the job itself); put -- before a command with dashed words",
        run = function(ctx)
          local opts, command, first = M.parse_run(ctx.raw.fargs or {})
          if #command == 0 then
            notify.warn("run: no command given")
            return
          end
          opts.name, opts.count = name_or_number(opts.name)
          if opts.direct then
            terminal.run(command, opts)
          else
            terminal.run(M.text_from(ctx.raw.args, first), opts)
          end
        end,
      },
    },
  })
end

return M
