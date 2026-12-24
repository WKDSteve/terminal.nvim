---@diagnostic disable: need-check-nil, undefined-field
-- need-check-nil and undefined-field are off for the whole file: a nil in a spec body fails the next assertion anyway, and luassert's assert.* and the stubbed vim.* fields are not in the annotations.
-- TESTS/context_spec.lua -- terminal.core.context against the real editor: one project, one key.

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local context = require("terminal.core.context")
local registry_mod = require("terminal.core.registry")

local is_windows = vim.fn.has("win32") == 1

describe("terminal.core.context (real editor)", function()
  local base, repo, saved_cwd

  before_each(function()
    saved_cwd = vim.fn.getcwd()
    -- A directory name longer than 8.3 allows, so a short spelling exists on Windows.
    base = vim.fn.tempname() .. "-a-long-directory-name"
    repo = base .. "/project"
    vim.fn.mkdir(repo .. "/.git", "p")
    vim.fn.writefile({ "x" }, repo .. "/file.txt")
  end)

  after_each(function()
    vim.cmd("silent! cd " .. vim.fn.fnameescape(saved_cwd))
    vim.cmd("enew")
    vim.fn.delete(base, "rf")
  end)

  --- The registry id a terminal named "main" gets when resolved from the current state.
  ---@return string
  local function id_now()
    local _, root = context.resolve("project", context.from_editor())
    return registry_mod.make_id(root, "main")
  end

  it("a file buffer and a cwd in the same project give the same registry id", function()
    vim.cmd("cd " .. vim.fn.fnameescape(repo))
    vim.cmd("enew")
    local from_cwd = id_now()
    vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/file.txt"))
    assert.equals(from_cwd, id_now())
  end)

  -- 8.3 short names exist on Windows only: the case is not registered elsewhere.
  if is_windows then
    it("an 8.3 short spelling of the cwd is the same project as the long one", function()
      -- Neovim's ":8" modifier does nothing; cmd.exe's %~s gives the short spelling.
      local out = vim.fn.system({
        "cmd",
        "/c",
        ('for %%I in ("%s") do @echo %%~sI'):format((repo:gsub("/", "\\"))),
      })
      -- `vim.fn.system` is typed `boolean|string|...` in newer runtimes: it is the output text here.
      local short = vim.trim(tostring(out))
      if short == "" or short:lower() == repo:gsub("/", "\\"):lower() then
        -- Inside a running case busted's pending(name) alone marks it pending; the stub also wants a block.
        ---@diagnostic disable-next-line: missing-parameter
        return pending("this volume has no 8.3 names for the test directory")
      end
      vim.cmd("cd " .. vim.fn.fnameescape(short))
      vim.cmd("enew") -- no file buffer: the root comes from the cwd alone
      local from_short = id_now()
      vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/file.txt"))
      assert.equals(from_short, id_now())
      -- and a terminal buffer (term://...) has no directory either
      vim.cmd("enew")
      vim.api.nvim_buf_set_name(0, "term://" .. short .. "//123:sh")
      assert.equals(from_short, id_now())
    end)
  end

  it("a symlinked cwd is the same project as its target", function()
    local link = base .. "/link"
    local ok = vim.uv.fs_symlink(repo, link, { dir = true })
    if not ok then
      -- Inside a running case busted's pending(name) alone marks it pending; the stub also wants a block.
      ---@diagnostic disable-next-line: missing-parameter
      return pending("cannot create a symlink here (needs a privilege on Windows)")
    end
    vim.cmd("cd " .. vim.fn.fnameescape(link))
    vim.cmd("enew")
    local from_link = id_now()
    -- the shell starts where `:pwd` says, whatever spelling the platform keeps for it; only the
    -- registry key is the real path
    local cwd = context.resolve("cwd", context.from_editor())
    assert.equals(vim.fs.normalize(vim.fn.getcwd()), cwd)
    vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/file.txt"))
    assert.equals(from_link, id_now())
  end)

  it("a directory without a git root is its own project, spelled with plain slashes", function()
    local plain = base .. "/plain"
    vim.fn.mkdir(plain, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(plain))
    vim.cmd("enew")
    local cwd, root = context.resolve("project", context.from_editor())
    -- the start directory is the directory itself; the key is its real path (a symlinked temp
    -- directory, as on macOS, makes the two differ)
    assert.equals(vim.fs.normalize(vim.fn.getcwd()), cwd)
    assert.equals(vim.fs.normalize(assert(vim.uv.fs_realpath(plain))), root)
    for _, path in ipairs({ cwd, root }) do
      assert.is_nil(path:find("\\", 1, true), "forward slashes only")
      assert.is_nil(path:find("/$"), "no trailing slash")
    end
  end)

  it("buffer mode: a new file in a folder that is not there yet starts in the cwd", function()
    vim.cmd("cd " .. vim.fn.fnameescape(repo))
    vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/not/yet/new.txt"))
    local cwd = context.resolve("buffer", context.from_editor())
    assert.equals(vim.fs.normalize(vim.fn.getcwd()), cwd)
    vim.fn.mkdir(repo .. "/not/yet", "p")
    cwd = context.resolve("buffer", context.from_editor())
    assert.equals("yet", vim.fs.basename(cwd))
  end)

  describe("a directory whose name holds a $NAME", function()
    local odd

    before_each(function()
      vim.env.TERMINAL_SPEC_DIR = "somewhere/else"
      odd = base .. "/$TERMINAL_SPEC_DIR"
      vim.fn.mkdir(odd, "p")
    end)

    after_each(function()
      vim.env.TERMINAL_SPEC_DIR = nil
    end)

    --- `path` as one spelling: real, forward slashes, nothing expanded.
    ---@param path string
    local function real(path)
      return vim.fs.normalize(assert(vim.uv.fs_realpath(path), path), { expand_env = false })
    end

    it("is where the terminal starts, not what the variable says", function()
      -- (`:cd` would expand the name itself)
      assert.equals(0, vim.uv.chdir(odd))
      vim.cmd("enew")
      for _, mode in ipairs({ "project", "cwd", "buffer" }) do
        local cwd, root = context.resolve(mode, context.from_editor())
        assert.equals(real(odd), real(cwd), mode)
        assert.equals(real(odd), root, mode)
      end
    end)

    it("is found as the project of a file in it", function()
      vim.fn.mkdir(odd .. "/.git/x", "p")
      vim.fn.mkdir(odd .. "/src", "p")
      -- (`:edit` would expand the name on Windows)
      local buf = vim.fn.bufadd(odd .. "/src/file.txt")
      vim.api.nvim_set_current_buf(buf)
      local cwd, root = context.resolve("project", context.from_editor())
      vim.cmd("enew")
      vim.api.nvim_buf_delete(buf, { force = true })
      assert.equals(real(odd), real(cwd))
      assert.equals(real(odd), root)
      local _, dir_root, folder = context.resolve_dir(odd .. "/src", context.from_editor())
      assert.equals(real(odd), dir_root)
      assert.equals("src/", folder)
    end)
  end)
end)
