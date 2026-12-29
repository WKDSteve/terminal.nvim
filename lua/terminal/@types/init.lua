---@meta
---@module 'terminal.@types'
--- Shared types of terminal.nvim.

---@alias Terminal.Layout "float"|"split"|"vsplit"|"tab"
---@alias Terminal.BackendName "auto"|"native"|"wezterm"|"tmux"
---@alias Terminal.CwdMode "project"|"buffer"|"cwd"
---@alias Terminal.ExitMode "close"|"close_on_success"|"keep"

---@class Terminal.FloatConfig
---@field width number Fraction of the editor (0 < x <= 1) or absolute columns (> 1).
---@field height number Fraction of the editor (0 < x <= 1) or absolute lines (> 1).
---@field border string|string[] Any value `nvim_open_win` accepts for `border`.
---@field title boolean Show the terminal name in the window title.
---@field title_pos "left"|"center"|"right"
---@field winblend integer 0 (opaque) .. 100 (transparent).
---@field zindex integer

---@class Terminal.SplitConfig
---@field size number Fraction of the editor (0 < x <= 1) or absolute cells (> 1).

---@class Terminal.WindowOptionsConfig
---@field enable boolean
---@field number boolean
---@field relativenumber boolean
---@field signcolumn string
---@field spell boolean
---@field cursorline boolean

---@class Terminal.KittyConfig
---@field enable boolean
---@field enter_padding integer
---@field enter_margin integer
---@field leave_padding integer
---@field leave_margin integer

---@class Terminal.AutoInsertConfig
---@field enable boolean
---@field events string[]

---@class Terminal.KeymapsConfig
---@field preset? boolean `false` binds nothing at all.
---@field toggle string|string[]|false
---@field normal_mode string|string[]|false
---@field copy_buffer string|string[]|false
---@field clear string|string[]|false
---@field window_left string|string[]|false
---@field window_down string|string[]|false
---@field window_up string|string[]|false
---@field window_right string|string[]|false
---@field nav_left string|string[]|false
---@field nav_down string|string[]|false
---@field nav_up string|string[]|false
---@field nav_right string|string[]|false
---@field cheatsheet string|string[]|false
---@field new string|string[]|false
---@field next string|string[]|false
---@field prev string|string[]|false
---@field goto string|string[]|false A pattern with `%d` for the digit 1 to 9
---@field overview string|string[]|false
---@field tab_new string|string[]|false
---@field tab_close string|string[]|false
---@field tab_help string|string[]|false
---@field tab_new_named string|string[]|false
---@field tab_help_insert string|string[]|false

---@class Terminal.RepoKeymapsConfig
---@field preset boolean
---@field refresh string|string[]|false
---@field copy string|string[]|false
---@field open string|string[]|false
---@field close string|string[]|false

---@class Terminal.ReposConfig
---@field keymaps Terminal.RepoKeymapsConfig|false
---@field refresh_ms integer
---@field local_interval_ms integer
---@field ci_interval_ms integer
---@field timeout_ms integer

---@class Terminal.CheatsheetConfig
---@field shell string Force a sheet by shell name; `""` detects it.
---@field dir string Folder of `<shell>.md` files, searched before the built-in sheets.
---@field shells table<string, string> Sheet file by shell name.

---@class Terminal.StatusConfig
---@field enable boolean
---@field export string|string[]|boolean "auto", an exporter name, a list of names, or false
---@field debounce_ms integer
---@field max_bytes integer
---@field timeout_ms integer How long the tmux exporter waits for tmux (ms)

---@class Terminal.NavigateConfig
---@field handoff string|string[]|boolean "auto", a name ("tmux", "wezterm"), a list, or false
---@field timeout_ms integer How long the hand-off command may run (ms)

---@class Terminal.SessionsConfig
---@field enable boolean Save and reopen the terminals with a sessions.nvim session
---@field commands "ask"|"run"|"never" What happens to a saved command: ask once, start it, or open a plain shell

---@class Terminal.MultiplexerConfig
---@field timeout_ms integer How long a tmux / `wezterm cli` call may take before it counts as hung (ms)

---@class Terminal.AdoptConfig
---@field refresh_ms integer Pause between two refreshes of an adopt view (ms)

---@class Terminal.PinConfig
---@field layout Terminal.Layout Layout of the new pane when `--layout` is not given

---@class Terminal.RunConfig
---@field name string Name of the terminal `run`/`send` use when none is given.

--- The signs in the bar.
---@class Terminal.TabSymbols
---@field active_left string
---@field active_right string
---@field output string
---@field exited string
---@field pane string
---@field new string
---@field overview string
---@field left string
---@field right string
---@field ellipsis string

---@class Terminal.TabsConfig
---@field enable boolean
---@field float boolean In the frame of a float.
---@field winbar boolean In the winbar of a split, vsplit or tab.
---@field show_name boolean
---@field show_hints boolean
---@field symbols Terminal.TabSymbols

--- The terminals of one project and what the overview and a click can do with them, whatever project
--- the editor is in by then. A failure has been shown to the user already.
---@class Terminal.Project
---@field root string
---@field terminals fun(): Terminal.Handle[] In the order of their numbers
---@field go fun(handle: Terminal.Handle): boolean, string|nil
---@field close fun(handle: Terminal.Handle): boolean, string|nil
---@field new fun(): boolean, string|nil
---@field next fun(): boolean, string|nil
---@field prev fun(): boolean, string|nil
---@field toggle fun(): boolean, string|nil
---@field overview fun(): boolean, string|nil Open the overview, or close it

--- One terminal in the bar.
---@class Terminal.BarTab
---@field number integer
---@field active? boolean
---@field state? "exited"|"output"|"pane"

---@class Terminal.BarPart
---@field text string
---@field kind string "fill", "gap", "name", "number", "active", "output", "exited", "pane" or "hint"
---@field number? integer What a click on it means

---@class Terminal.BarTextOpts
---@field width integer
---@field fill string One cell: the line of the frame, or a blank
---@field name? string
---@field tabs Terminal.BarTab[] In the order of their numbers
---@field hints? Terminal.BarPart[]
---@field symbols Terminal.TabSymbols

---@class Terminal.Config
---@field backend Terminal.BackendName
---@field layout Terminal.Layout
---@field float Terminal.FloatConfig
---@field split Terminal.SplitConfig
---@field tabs Terminal.TabsConfig
---@field cwd Terminal.CwdMode
---@field shell string|string[] `""` = the 'shell' option.
---@field env table<string, string>
---@field start_insert boolean
---@field on_exit Terminal.ExitMode
---@field default_name string Name of the terminal `toggle()` uses without a name or count.
---@field window_options Terminal.WindowOptionsConfig
---@field kitty Terminal.KittyConfig
---@field auto_insert Terminal.AutoInsertConfig
---@field run Terminal.RunConfig
---@field status Terminal.StatusConfig
---@field navigate Terminal.NavigateConfig
---@field multiplexer Terminal.MultiplexerConfig
---@field adopt Terminal.AdoptConfig
---@field pin Terminal.PinConfig
---@field sessions Terminal.SessionsConfig
---@field cheatsheet Terminal.CheatsheetConfig
---@field keymaps Terminal.KeymapsConfig
---@field repos Terminal.ReposConfig
---@field tree boolean|Terminal.TreeOptions "Terminal here" on a node of a tree view (`terminal.integrations.tree`)
---@field commands boolean

---@class Terminal.FloatOptions
---@field width? number Fraction of the editor (0 < x <= 1) or absolute columns (> 1).
---@field height? number Fraction of the editor (0 < x <= 1) or absolute lines (> 1).
---@field border? string|string[] Any value `nvim_open_win` accepts for `border`.
---@field title? boolean Show the terminal name in the window title.
---@field title_pos? "left"|"center"|"right"
---@field winblend? integer 0 (opaque) .. 100 (transparent).
---@field zindex? integer

---@class Terminal.SplitOptions
---@field size? number Fraction of the editor (0 < x <= 1) or absolute cells (> 1).

---@class Terminal.WindowOptionsOptions
---@field enable? boolean
---@field number? boolean
---@field relativenumber? boolean
---@field signcolumn? string
---@field spell? boolean
---@field cursorline? boolean

---@class Terminal.KittyOptions
---@field enable? boolean
---@field enter_padding? integer
---@field enter_margin? integer
---@field leave_padding? integer
---@field leave_margin? integer

---@class Terminal.AutoInsertOptions
---@field enable? boolean
---@field events? string[]

---@class Terminal.KeymapsOptions
---@field preset? boolean `false` binds nothing at all.
---@field toggle? string|string[]|false
---@field normal_mode? string|string[]|false
---@field copy_buffer? string|string[]|false
---@field clear? string|string[]|false
---@field window_left? string|string[]|false
---@field window_down? string|string[]|false
---@field window_up? string|string[]|false
---@field window_right? string|string[]|false
---@field nav_left? string|string[]|false
---@field nav_down? string|string[]|false
---@field nav_up? string|string[]|false
---@field nav_right? string|string[]|false
---@field cheatsheet? string|string[]|false
---@field new? string|string[]|false
---@field next? string|string[]|false
---@field prev? string|string[]|false
---@field goto? string|string[]|false A pattern with `%d` for the digit 1 to 9
---@field overview? string|string[]|false
---@field tab_new? string|string[]|false
---@field tab_close? string|string[]|false
---@field tab_help? string|string[]|false
---@field tab_new_named? string|string[]|false
---@field tab_help_insert? string|string[]|false

---@class Terminal.RepoKeymapsOptions
---@field preset? boolean `false` binds none of them.
---@field refresh? string|string[]|false
---@field copy? string|string[]|false
---@field open? string|string[]|false
---@field close? string|string[]|false

---@class Terminal.ReposOptions
---@field keymaps? Terminal.RepoKeymapsOptions|false Keys of the `:Terminal repos` float
---@field refresh_ms? integer How often the open float redraws itself (from 50)
---@field local_interval_ms? integer Smallest time between two `git status` runs of a repository
---@field ci_interval_ms? integer Smallest time between two `gh` queries of a repository
---@field timeout_ms? integer How long one `git` or `gh` process may run

---@class Terminal.CheatsheetOptions
---@field shell? string Force a sheet by shell name; `""` detects it.
---@field dir? string Folder of `<shell>.md` files, searched before the built-in sheets.
---@field shells? table<string, string> Sheet file by shell name.

---@class Terminal.StatusOptions
---@field enable? boolean
---@field export? string|string[]|boolean "auto", an exporter name, a list of names, or false
---@field debounce_ms? integer
---@field max_bytes? integer
---@field timeout_ms? integer

---@class Terminal.NavigateOptions
---@field handoff? string|string[]|boolean "auto", a name ("tmux", "wezterm"), a list, or false
---@field timeout_ms? integer

---@class Terminal.SessionsOptions
---@field enable? boolean
---@field commands? "ask"|"run"|"never"

---@class Terminal.MultiplexerOptions
---@field timeout_ms? integer

---@class Terminal.AdoptOptions
---@field refresh_ms? integer

---@class Terminal.PinOptions
---@field layout? Terminal.Layout

---@class Terminal.RunOptions
---@field name? string Name of the terminal `run`/`send` use when none is given.

---@class Terminal.TreeOptions
---@field key? string|string[]|false Key(s) in the tree buffer (default: none; the action is in the menu)

--- What a user passes to `setup()`: the shape of `Terminal.Config` with every key optional -- a key
--- that is left out keeps its default. (`Terminal.Config` is the resolved result.)
---@class Terminal.Options
---@field backend? Terminal.BackendName
---@field layout? Terminal.Layout
---@field float? Terminal.FloatOptions
---@field split? Terminal.SplitOptions
---@field cwd? Terminal.CwdMode
---@field shell? string|string[] `""` = the 'shell' option.
---@field env? table<string, string>
---@field start_insert? boolean
---@field on_exit? Terminal.ExitMode
---@field default_name? string Name of the terminal `toggle()` uses without a name or count.
---@field window_options? Terminal.WindowOptionsOptions
---@field kitty? Terminal.KittyOptions
---@field auto_insert? Terminal.AutoInsertOptions
---@field run? Terminal.RunOptions
---@field status? Terminal.StatusOptions
---@field navigate? Terminal.NavigateOptions
---@field multiplexer? Terminal.MultiplexerOptions
---@field adopt? Terminal.AdoptOptions
---@field pin? Terminal.PinOptions
---@field sessions? Terminal.SessionsOptions
---@field cheatsheet? Terminal.CheatsheetOptions
---@field keymaps? Terminal.KeymapsOptions
---@field repos? Terminal.ReposOptions
---@field tree? boolean|Terminal.TreeOptions "Terminal here" on a node of a tree view: `true` (default) offers it, a table also puts it on a key in the tree buffer, `false` does not offer it
---@field commands? boolean

--- Who a call is about: the project root plus a name identify a terminal.
---@class Terminal.Target
---@field name? string Terminal name; wins over `count`
---@field count? number `3` -> the terminal with number 3, created when there is none (1 is always the default terminal; fractions are cut off; 9999 is the largest); 0/nil -> the default name (`toggle`: the terminal in use, `send` and `run`: the `run.name` terminal)
---@field number? integer The number a terminal that is created asks for; when it is taken, or above 9999, it gets the smallest free one (a session gives its terminals their numbers back with it)
---@field layout? Terminal.Layout Overrides the configured layout for this call
---@field refuse_successor? boolean Set by `send`: what was started with `direct` and is gone is not replaced by a shell
---@field focus? boolean Take focus (default true)
---@field dir? string A directory: the terminal belongs to the project of that directory and, when it is new, starts there. Without `name` and `count` it is named after the folder (its path below the project root with a slash at the end, `docs/api/`; the root itself: the default name). Relative: from the cwd. Not a directory: the call fails

--- Options of `new`.
---@class Terminal.NewOpts
---@field name? string Its name (default: its number); one that is in use is refused
---@field layout? Terminal.Layout Overrides the configured layout and gives it a window of its own
---@field focus? boolean Take focus (default true)
---@field dir? string A directory: the terminal belongs to its project and starts there

--- What `summary` reports for a statusline.
---@class Terminal.Summary
---@field count integer Live terminals of this project (a native one whose job ended is not counted)
---@field visible integer Of those, how many are shown in a window right now (native terminals)
---@field current? string The name of the terminal whose buffer is the current one

--- Options of `send`.
---@class Terminal.SendOpts: Terminal.Target
---@field newline? boolean Append a line ending (execute the line)

--- Options of `run`.
---@class Terminal.RunOpts: Terminal.Target
---@field direct? boolean Start the command as the terminal's job itself (needs an argv list)
---@field on_exit? fun(code: integer) With `direct`: called once with the exit code
---@field cwd? string With `direct`: working directory of the job (default: the project's)
---@field title? string With `direct`: window title of a float (default: the terminal's name)
---@field float? table With `direct`: overrides of the `float` config for this window
---@field close? "always"|"success"|"never" With `direct`: remove the terminal when the job ends (default "never")
---@field start_insert? boolean With `direct`: enter terminal mode when it has focus (default true)
---@field env? table<string, string> With `direct`: extra environment for the job (native backend only: tmux and WezTerm refuse it)
---@field session? boolean With `direct`: `false` keeps the terminal out of a saved session (sessions integration), so it is never reopened without `env` and `on_open` (default true)
---@field on_open? fun(handle: Terminal.Handle) With `direct`: called once the window and job exist (set buffer keymaps here)

--- The facade's mutable state.
---@class Terminal.State
---@field ready boolean
---@field registry Terminal.Registry
---@field backends table<string, Terminal.Backend>
---@field backend? Terminal.Backend
---@field env table<string, string|nil> The environment `setup()` looked at
---@field unavailable table<string, string> Multiplexer backends found unusable, with the reason
---@field queued table<string, Terminal.Handle> By id: the terminal texts were last queued for (or the one that replaced it)
---@field deps Terminal.ContextDeps

--- One text of `send` that waits for its turn (`terminal.core.send_queue`).
---@class Terminal.QueuedText
---@field handle Terminal.Handle The terminal the call meant
---@field payload string
---@field start? fun(on_done: fun(ok: boolean, err: string|nil)) The delivery `prepare_send` made for `handle`
---@field ask boolean Ask whether the pane is there before it is typed
---@field target Terminal.Target For the new pane, should this one be gone
---@field at Terminal.Resolved
---@field for_shell? boolean A command line for a shell, which a new pane may take
---@field report fun(handle: Terminal.Handle, ok: boolean, err: string|nil)

--- The facade's internals, handed to the modules it delegates to (`pin`, `adopt`) so they need not
--- require the facade back.
---@class Terminal.Host
---@field fail fun(err: string|nil) Report a problem to the user
---@field resolve fun(target: Terminal.Target|nil, fallback?: string): string|nil, string, string, integer|nil On failure `nil, err`; else name, cwd, root and the number a count asked for. `fallback`: the name without `name`, `count` and a folder name (default: `default_name`)
---@field find_live fun(root: string, name: string): Terminal.Handle|nil
---@field backend_of fun(handle: Terminal.Handle): Terminal.Backend
---@field vacate fun(handle: Terminal.Handle): boolean, string|nil End a terminal, and one its `on_exit` starts under the same name
---@field multiplexer fun(name: string): Terminal.Backend|nil, string|nil
---@field backend fun(): Terminal.Backend
---@field build_spec fun(name: string, cwd: string, root: string, extra?: Terminal.SpawnExtra): Terminal.SpawnSpec
---@field with_rerun fun(spec: Terminal.SpawnSpec, rerun?: Terminal.RunRecord) Put a `run` with `direct`'s `close`, `title` and `float` (and the record) on a spec
---@field state Terminal.State

--- What a backend needs to start a terminal.
---@class Terminal.SpawnSpec
---@field name string
---@field root? string Project root; defaults to `cwd`.
---@field number? integer The number it asks for in its project (`Terminal.Handle.number`).
---@field cmd? string|string[] nil = the configured shell.
---@field cwd string
---@field env? table<string, string>
---@field layout Terminal.Layout
---@field window? integer Native: show it in this window, which shows another terminal, instead of opening one (`layout` does not count then).
---@field float? Terminal.FloatConfig
---@field split? Terminal.SplitConfig
---@field start_insert? boolean Enter terminal mode (native backend) once it is up.
---@field focus? boolean `false`: the user stays where they were (default: the terminal takes focus).
---@field on_exit? Terminal.ExitMode
---@field on_exit_cb? fun(code: integer) Called once with the job's exit code.
---@field title? string Window title of a float (default: `name`).
---@field session? boolean `false`: the terminal is left out of a saved session (native backend, `Terminal.Handle.session`).
---@field rerun? Terminal.RunRecord What `run` with `direct` was given, kept on the handle (`Terminal.Handle.rerun`).

--- The options of a `run` with `direct` that a saved session repeats when it starts the command
--- again (`env` and the callbacks are not: a sidecar holds no secrets and no code).
---@class Terminal.RunRecord
---@field close? "always"|"success"|"never"
---@field title? string
---@field float? table Overrides of the `float` config
---@field env? table<string, string> Kept in memory only, so that a `pin` does not drop it

--- The extras `build_spec` takes on top of the configuration.
---@class Terminal.SpawnExtra
---@field layout? Terminal.Layout
---@field start_insert? boolean
---@field focus? boolean
---@field number? integer
---@field window? integer
---@field on_exit_cb? fun(code: integer)

--- Where a terminal is and whether it has focus, from one query to its backend.
---@class Terminal.Probe
---@field visible boolean
---@field focused boolean

--- What the facade already learned about a terminal (`toggle` probed it) and hands to `open`.
---@class Terminal.OpenKnown
---@field handle Terminal.Handle
---@field where? Terminal.Probe nil = the backend could not be asked

--- Name, directory and project root of one call, resolved once.
---@class Terminal.Resolved
---@field name string
---@field cwd string
---@field root string
---@field number? integer The number a count asked for

--- How a backend is asked to close a terminal.
---@class Terminal.CloseOpts
---@field successor? boolean Native: the window of the terminal goes to the one of the project that was used before it, instead of being closed (a person closed it; not when it is replaced, pinned or taken down)
---@field gone? boolean The caller has just seen that the pane does not exist (multiplexer backends skip their CLI)

--- Diagnostic counts per severity.
---@class Terminal.DiagCounts
---@field error? integer
---@field warn? integer
---@field info? integer
---@field hint? integer

--- Where a floating terminal window goes, as `nvim_open_win` takes it. `width` and `height` are
--- the content size: a border takes its two cells out of what the user configured.
---@class Terminal.FloatGeometry
---@field row integer
---@field col integer
---@field width integer
---@field height integer

--- One terminal as the registry and the backends see it.
---
--- A handle is a **live reference** into the registry: the facade (`terminal.list()`, `open()`,
--- `run{direct}`, `pin()`) returns the very table the backends keep up to date. Read it, never
--- write to it -- a caller that changes `exited`, `job` or `pane` corrupts the registry. (Config
--- getters are the opposite: they return copies.)
---@class Terminal.Handle
---@field id string Unique, `<root>::<name>`.
---@field name string
---@field number integer Its number in the project: 1 is the default terminal, the others count from 2 and keep theirs. Set when it is registered.
---@field used? integer When it had the focus last: a larger value is more recent (nil: never).
---@field root string Project root (or cwd) the terminal belongs to.
---@field backend string Backend name.
---@field bufnr? integer Native backend only.
---@field job? integer Native backend only: the terminal channel.
---@field started_ns? integer Native backend only: `vim.uv.hrtime()` when the job was started.
---@field pane? string Multiplexer backends only: the pane id.
---@field gone? boolean Multiplexer backends only: removed because the pane did not exist any more, not closed by anybody.
---@field replaced_by? Terminal.Handle Opened in the place of this one, which was `gone`, while texts waited for it.
---@field lost? string Why the texts that wait for this `gone` pane are not sent: no new one could be started.
---@field layout Terminal.Layout
---@field exited? boolean
---@field unseen? boolean Native backend only: it printed something since it was last on the screen.
---@field away? { grace: integer, blank: boolean } Native backend only, while it is in no window: until when output does not count as new, and whether it had shown nothing yet.
---@field watched? boolean Native backend only: somebody listens for that.
---@field exit_code? integer
---@field disposed? boolean Set once the terminal was removed on purpose.
---@field handed_over? boolean Its window went to another terminal already, its `on_exit` is still to come.
---@field cmd? string|string[] The command it was started with (nil: the shell). Used by `pin`.
---@field cwd? string The directory it was started in. Used by `pin`.
---@field session? boolean `false`: started by `run` with `session = false`, left out of a saved session (native backend only).
---@field rerun? Terminal.RunRecord Started by `run` with `direct`: its `close`, `title` and `float`, which a saved session repeats (native backend only). Set as long as the handle lives, on every backend: `run` without `direct` types nothing into it while the command runs.

---@class Terminal.Backend
---@field name string
---@field available fun(env: table<string, string|nil>): boolean, string|nil
---@field spawn fun(spec: Terminal.SpawnSpec): Terminal.Handle|nil, string|nil
---@field send fun(handle: Terminal.Handle, text: string): boolean, string|nil
---@field prepare_send? fun(handle: Terminal.Handle, text: string): (fun(on_done: fun(ok: boolean, err: string|nil)))|nil, string|nil `send` without blocking (multiplexer backends): refuses at once, else returns the delivery
---@field focus fun(handle: Terminal.Handle): boolean, string|nil
---@field list fun(): Terminal.Handle[]
---@field close fun(handle: Terminal.Handle, opts?: Terminal.CloseOpts): boolean, string|nil
---@field ping? fun(): boolean, string|nil Whether the multiplexer answers right now (`pin` asks before it ends a terminal)
---@field preflight? fun(spec: Terminal.SpawnSpec): boolean, string|nil What the backend refuses to start, without side effects (multiplexer backends: `env`, an unknown layout); `pin` and `run` with `direct` ask it before they close the terminal they replace
---@field capture? fun(handle: Terminal.Handle): string|nil, string|nil Screen text (multiplexer panes only)
---@field capture_async? fun(handle: Terminal.Handle, on_done: fun(text: string|nil, err: string|nil)) `capture` without blocking; `on_done` runs on the main loop
---@field visible? fun(handle: Terminal.Handle): boolean|nil nil = could not be asked (a multiplexer that did not answer); never "gone"
---@field focused? fun(handle: Terminal.Handle): boolean
---@field probe? fun(handle: Terminal.Handle): Terminal.Probe|nil, string|nil Both in one query; nil = could not be asked
---@field probe_async? fun(handle: Terminal.Handle, on_done: fun(there: boolean|nil, err: string|nil)) Whether the pane exists, without blocking (multiplexer backends, used by the queue of `send`); `on_done` runs on the main loop, nil = could not be asked
---@field show? fun(handle: Terminal.Handle, spec: Terminal.SpawnSpec): boolean, string|nil
---@field hide? fun(handle: Terminal.Handle): boolean, string|nil

-- ---------------------------------------------------------------------------
-- pin.lua

---@class Terminal.PinOpts
---@field backend? "tmux"|"wezterm" Where to start it (default: tmux inside tmux, else wezterm)
---@field layout? Terminal.Layout Default `pin.layout` ("vsplit")

---@class Terminal.PinPlan
---@field name string
---@field cwd string
---@field root string
---@field handle Terminal.Handle The native terminal that is replaced
---@field backend Terminal.Backend The multiplexer that takes over
---@field spec Terminal.SpawnSpec What the pane is started with
---@field restore Terminal.SpawnSpec What starts the native terminal again if the pane cannot be

return {}
