---@module 'terminal.bindings.repo_keys'
--- The keys of the repository status float as named actions (`repos.keymaps`). A module of its own,
--- so that `setup()` can make the actions known (and report a wrong name) without loading the float.
---@see terminal.repos.panel

local M = {}

local ORDER = { "refresh", "copy", "open", "close" }

--- Register the actions and bind them in `buf`. Without a buffer they are only made known.
--- `close` is the last one: a key given to two actions goes to the later one, so it can still close
--- the float.
---@param buf? integer
---@param opts? Terminal.RepoPanelOpts What `refresh` is called with
---@return nil
function M.register(buf, opts)
  -- (the defaults are always a table; `false` is something only a user sets)
  local defaults = require("terminal.config.DEFAULTS").repos.keymaps --[[@as Terminal.RepoKeymapsConfig]]
  local function action(name, desc, rhs)
    return { default = defaults[name], mode = "n", desc = desc, rhs = rhs, opts = { nowait = true } }
  end
  local function panel()
    return require("terminal.repos.panel")
  end
  local actions = {
    refresh = action("refresh", "Ask git and gh again now", function()
      panel().refresh(vim.tbl_extend("force", opts or {}, { force = true }))
    end),
    copy = action("copy", "Copy the approval command of the repository", function()
      panel().copy_command()
    end),
    open = action("open", "Open the newest CI run in the browser", function()
      panel().open_run()
    end),
    close = action("close", "Close the repository status", function()
      panel().close()
    end),
  }
  require("lib.nvim.bindings.keymap").register(
    "terminal",
    { order = ORDER, actions = actions },
    require("terminal.config").get("repos.keymaps"),
    { surface = "repos", buffer = buf, bind = buf ~= nil }
  )
end

return M
