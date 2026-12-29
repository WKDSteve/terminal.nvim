---@module 'terminal.core.context'
--- What a terminal is *for*: the project root it belongs to and the name it gets.
---
--- The editor is read through an injected `deps` table so the decisions are testable without
--- one; `from_editor()` builds the real thing.

local M = {}

--- The canonical spelling of a directory, so that one project has ONE registry key: the real path
--- (8.3 short names and symlinks resolved), forward slashes, an upper-case drive letter.
--- `getcwd()` keeps the spelling it was changed with while a file buffer's name arrives in the long
--- form; without this a terminal toggled from a terminal buffer would not find itself again.
--- Only the KEY is canonical: the shell starts in the directory the user is in, spelled as the
--- user spelled it (a junction or symlink stays what `:pwd` shows).
---@param path string
---@return string
local function canonical(path)
  local key = require("lib.nvim.fs.normkey")(path)
  return key ~= "" and key or path
end

--- The directory with a `.git` at or above `path`. Not `vim.fs.root`: that one hands what it found
--- through `vim.fs.normalize`, which reads a directory called `$HOME` or `$lang` as a variable and
--- answers with another path.
---@param path string Absolute
---@return string|nil
local function git_root(path)
  local dir = path ---@type string|nil
  while dir do
    if vim.uv.fs_stat(vim.fs.joinpath(dir, ".git")) then
      return dir
    end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent ~= "." and parent or nil
  end
  return nil
end

--- The buffer variable of a native terminal, `{ root = <its project> }`.
M.BUFFER_VAR = "terminal_nvim"

---@internal
--- Set while `at` runs: the directory that stands for the working directory, with no buffer beside it.
---@type string|nil
local pinned = nil

---@internal
--- `at` runs, also without a pinned directory: the terminal with the cursor has no say then.
local about_a_directory = false

--- Run `fn` with the project of `dir` as the current one, whatever buffer has the cursor. For work
--- that is about the working directory and only happens to run while some file is shown. Without a
--- repository above `dir` a file with the cursor still counts: it is the only hint at a project there is.
---@generic T
---@param dir string
---@param fn fun(): T, any
---@return T
---@return any
function M.at(dir, fn)
  local before, before_about = pinned, about_a_directory
  pinned = git_root(dir) and dir or pinned
  about_a_directory = true
  local ok, a, b = pcall(fn)
  pinned, about_a_directory = before, before_about
  if not ok then
    error(a, 0)
  end
  return a, b
end

--- The deps backed by the running editor.
---@return Terminal.ContextDeps
function M.from_editor()
  return {
    cwd = function()
      return pinned or vim.fn.getcwd()
    end,
    bufname = function()
      return pinned and "" or vim.api.nvim_buf_get_name(0)
    end,
    root = function(path)
      local start = path ~= "" and path or vim.fn.getcwd()
      return git_root(start)
    end,
    terminal = function()
      if about_a_directory then
        return nil
      end
      local own = vim.b[M.BUFFER_VAR]
      return type(own) == "table" and type(own.root) == "string" and own.root or nil
    end,
    key = canonical,
    isdir = function(path)
      return vim.fn.isdirectory(path) == 1
    end,
  }
end

---@internal
--- A `$NAME` in the path is a name on disk, never a variable: these are paths the editor reports or
--- a caller names, and a folder called `$HOME` would otherwise become another directory.
---@param p string
---@return string
local function normalize(p)
  local out = vim.fs.normalize(p, { expand_env = false }):gsub("/+$", "")
  -- A filesystem root loses its only slash above: "/" -> "", "C:/" -> "C:" (a drive-relative path).
  if out == "" then
    return "/"
  elseif out:find("^%a:$") then
    return out .. "/"
  end
  return out
end

--- Directory a new terminal starts in, and the root that identifies its project.
---
--- `mode`: "project" = the git root of the current buffer (else the cwd), "buffer" = the
--- directory of the current buffer (else the cwd, also while that directory does not exist yet: a new
--- file whose folder is made at the first write), "cwd" = the cwd. The first result is where
--- the shell starts (spelled as the user is in it); the second is the project's registry key
--- (canonical, the same for every spelling of the directory).
---
--- With the cursor in a terminal, that terminal's project is the project: the working directory may
--- be in another one by now, and a call from a terminal is about its neighbours.
---@param mode Terminal.CwdMode
---@param deps Terminal.ContextDeps
---@return string cwd
---@return string root
function M.resolve(mode, deps)
  local cwd = normalize(deps.cwd())
  local bufname = deps.bufname()
  local buf_dir = nil
  if bufname ~= "" and not bufname:find("^%a[%w+.-]*://") then
    buf_dir = normalize(vim.fs.dirname(bufname))
  end

  local project = deps.root(buf_dir or cwd)
  local top = normalize(project or cwd)
  local root = deps.key and normalize(deps.key(top)) or top

  local own = deps.terminal and deps.terminal()
  if own and own ~= root then
    return own, own
  end

  if mode == "cwd" then
    return cwd, root
  elseif mode == "buffer" then
    local there = buf_dir and (deps.isdir == nil or deps.isdir(buf_dir))
    return there and buf_dir or cwd, root
  end
  return top, root
end

--- A directory named by the caller (`Terminal.Target.dir`): where the terminal starts, the project
--- it belongs to, and the name it gets when the caller gave none.
---
--- The project is the git root above the directory; without one, the project the editor is in when
--- the directory lies in it, else the directory itself. So a terminal opened for a folder is
--- listed with the other terminals of that project. Its name is the path of the folder below that
--- root with a slash at the end (`docs/api/`), which tells two folders of one project apart and a
--- folder from a terminal named by default or by count; the root itself has no such name (nil: the caller's default applies, so the directory of the
--- project is the project's own terminal). The name is taken from the canonical spelling, so every
--- spelling of one folder (8.3, a symlink, the case of a drive letter) is one terminal.
---
--- A relative directory is read from the cwd; `~` is the home directory; a `$` is a character of
--- the name. What is not a directory on disk is refused, never replaced by the cwd.
---@param dir any
---@param deps Terminal.ContextDeps
---@return string|nil cwd # nil: `root_or_err` is the reason
---@return string root_or_err
---@return string|nil folder # Name for the terminal; nil: the directory is the project root
function M.resolve_dir(dir, deps)
  if type(dir) ~= "string" or dir == "" then
    return nil, "target.dir must be a non-empty string"
  end
  local path = normalize(dir)
  if not (path:find("^/") or path:find("^%a:/")) then
    path = normalize(vim.fs.joinpath(normalize(deps.cwd()), path))
  end
  local isdir = deps.isdir or function(p)
    return vim.fn.isdirectory(p) == 1
  end
  if not isdir(path) then
    return nil, ("target.dir is not a directory: %s"):format(dir)
  end

  local key = deps.key or function(p)
    return p
  end
  local own = normalize(key(path))
  ---@param root string
  ---@return string|nil rest # The path of `own` below `root`; nil: not below it
  local function below(root)
    local prefix = root:sub(-1) == "/" and root or (root .. "/")
    return own:sub(1, #prefix) == prefix and own:sub(#prefix + 1) or nil
  end

  local root
  local top = deps.root(path)
  if top then
    root = normalize(key(normalize(top)))
  else
    -- No project above the directory. A folder of the project the editor is in belongs to that
    -- project (a tree without git still has one list of terminals); any other is its own.
    local _, current = M.resolve("project", deps)
    root = (own == current or below(current)) and current or own
  end

  local folder = nil
  if own ~= root then
    local rest = below(root)
    if rest then
      -- The slash at the end marks a folder name: a folder called `main`, `run` or `3` must not
      -- be taken for the default terminal, the run terminal or the terminal of a count.
      folder = rest .. "/"
    else
      -- the root is not above the directory in its canonical spelling (a link out of the
      -- project): the last component still tells the folder from the project's own terminal
      folder = vim.fs.basename(own) .. "/"
    end
  end
  return path, root, folder
end

--- The number a count asks for (`3<A-h>` -> terminal 3). "No count" is `nil` or `0` (what
--- `vim.v.count` is without one) and has no number; anything else that is not a number from 1 to
--- `registry.MAX_NUMBER` is a mistake of the caller and is reported, not read as "no count". A fraction is
--- cut off (`3.9` -> 3).
---@param count number|nil
---@return integer|nil number
---@return string|nil err
function M.number_for_count(count)
  if count == nil or count == 0 then
    return nil, nil
  end
  local max = require("terminal.core.registry").MAX_NUMBER
  if type(count) == "number" and count >= 1 and count < max + 1 then
    return math.floor(count), nil
  end
  return nil,
    ("count must be a number from 1 to %d (0 or nil: the default terminal), got %s"):format(
      max,
      tostring(count)
    )
end

return M
