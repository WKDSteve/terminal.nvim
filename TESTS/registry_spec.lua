---@diagnostic disable: need-check-nil, undefined-field, redundant-parameter
-- need-check-nil, undefined-field and redundant-parameter are off for the whole file: a nil in a spec body fails the next assertion anyway, luassert's assert.* and the stubbed vim.* fields are not in the annotations, and luassert takes a failure message as its last argument, which its type stub does not declare.
-- TESTS/registry_spec.lua -- terminal.core.registry, terminal.core.context, terminal.backends

-- Hermetic: no multiplexer variables from the terminal the specs are run in.
dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

local registry = require("terminal.core.registry")
local context = require("terminal.core.context")
local backends = require("terminal.backends")

---@return Terminal.Handle
local function handle(root, name, extra)
  return vim.tbl_extend("force", {
    id = registry.make_id(root, name),
    name = name,
    root = root,
    backend = "native",
    layout = "float",
  }, extra or {})
end

describe("terminal.core.registry", function()
  it("keeps instances apart: two registries share nothing", function()
    local a, b = registry.new(), registry.new()
    a:add(handle("/p", "main"))
    assert.equals(1, a:count())
    assert.equals(0, b:count())
  end)

  it("finds a terminal by root and name, and by buffer", function()
    local r = registry.new()
    r:add(handle("/p", "main", { bufnr = 7 }))
    assert.equals("main", r:find("/p", "main").name)
    assert.is_nil(r:find("/q", "main"))
    assert.equals("main", r:find_by_buf(7).name)
    assert.is_nil(r:find_by_buf(8))
  end)

  it("lists in creation order, optionally for one project, and survives a replace", function()
    local r = registry.new()
    r:add(handle("/p", "a"))
    r:add(handle("/q", "b"))
    r:add(handle("/p", "c"))
    r:add(handle("/p", "a", { layout = "tab" }))
    assert.equals(3, r:count())
    assert.same(
      { "a", "b", "c" },
      vim.tbl_map(function(h)
        return h.name
      end, r:list())
    )
    assert.same(
      { "a", "c" },
      vim.tbl_map(function(h)
        return h.name
      end, r:list("/p"))
    )
    assert.equals("tab", r:find("/p", "a").layout)
  end)

  it("removes a terminal and returns it; removing twice is harmless", function()
    local r = registry.new()
    r:add(handle("/p", "a"))
    assert.equals("a", r:remove(registry.make_id("/p", "a")).name)
    assert.is_nil(r:remove(registry.make_id("/p", "a")))
    assert.equals(0, r:count())
  end)
end)

describe("terminal.core.registry: numbers", function()
  ---@param r Terminal.Registry
  ---@param root string
  ---@return string "1 main, 2 api"
  local function numbers(r, root)
    return table.concat(
      vim.tbl_map(function(h)
        return ("%d %s"):format(h.number, h.name)
      end, r:by_number(root)),
      ", "
    )
  end

  it("the default terminal is 1, the others get the smallest free one from 2 up", function()
    local r = registry.new()
    r:add(handle("/p", "api"))
    r:add(handle("/p", "run"))
    r:add(handle("/p", "main"))
    r:add(handle("/q", "docs/"))
    assert.equals("1 main, 2 api, 3 run", numbers(r, "/p"))
    assert.equals("2 docs/", numbers(r, "/q"), "every project counts for itself")
  end)

  it("nobody moves up when a number becomes free, and the free one is given again", function()
    local r = registry.new()
    for _, name in ipairs({ "main", "a", "b", "c" }) do
      r:add(handle("/p", name))
    end
    r:remove(registry.make_id("/p", "a"))
    assert.equals("1 main, 3 b, 4 c", numbers(r, "/p"))
    r:add(handle("/p", "d"))
    assert.equals("1 main, 2 d, 3 b, 4 c", numbers(r, "/p"))
  end)

  it("a terminal that is replaced hands its number on", function()
    local r = registry.new()
    r:add(handle("/p", "a"))
    r:add(handle("/p", "b"))
    r:remove(registry.make_id("/p", "a"))
    r:add(handle("/p", "b", { layout = "tab" }))
    assert.equals("3 b", numbers(r, "/p"))
  end)

  it("a wanted number is given when it is free, 1 only to the default terminal", function()
    local r = registry.new()
    r:add(handle("/p", "a", { number = 5 }))
    r:add(handle("/p", "b", { number = 5 }))
    r:add(handle("/p", "c", { number = 1 }))
    r:add(handle("/p", "main", { number = 7 }))
    assert.equals("1 main, 2 b, 3 c, 5 a", numbers(r, "/p"))
  end)

  it("a wanted number the bar has no click for is not given", function()
    local r = registry.new()
    for i, wanted in ipairs({ 10000, 10001, 10002, 12345 }) do
      local h = { id = "/p::t" .. i, name = "t" .. i, root = "/p", number = wanted }
      r:add(h)
      assert.equals(i + 1, h.number, "asked for " .. wanted)
    end
    local last = { id = "/p::last", name = "last", root = "/p", number = 9999 }
    r:add(last)
    assert.equals(9999, last.number)
  end)

  it('a terminal called "3" is number 3 when that is free; one called "1" never is 1', function()
    local r = registry.new()
    r:add(handle("/p", "3"))
    r:add(handle("/p", "1"))
    assert.equals("2 1, 3 3", numbers(r, "/p"))
    r:add(handle("/q", "api", { number = 3 }))
    r:add(handle("/q", "3"))
    assert.equals("2 3, 3 api", numbers(r, "/q"))
  end)

  it("another default name takes the 1 over", function()
    local r = registry.new()
    r:add(handle("/p", "main"))
    r:add(handle("/p", "a"))
    r:set_default("a")
    assert.equals("1 a, 2 main", numbers(r, "/p"))
  end)

  it("names a new terminal after its number, and dodges a name that is taken", function()
    local r = registry.new("sh")
    assert.equals("sh", r:name_for("/p", 1))
    assert.equals("4", r:name_for("/p", 4))
    r:add(handle("/p", "4", { number = 9 }))
    assert.equals("4-2", r:name_for("/p", 4))
  end)

  it("lists by use, the latest first; never used ones follow by number", function()
    local r = registry.new()
    for _, name in ipairs({ "main", "a", "b", "c" }) do
      r:add(handle("/p", name))
    end
    for _, name in ipairs({ "b", "c", "b" }) do
      local used = r:find("/p", name)
      ---@cast used Terminal.Handle
      r:touch(used)
    end
    assert.same(
      { "b", "c", "main", "a" },
      vim.tbl_map(function(h)
        return h.name
      end, r:by_use("/p"))
    )
  end)
end)

describe("terminal.core.context", function()
  ---@param cwd string
  ---@param bufname string
  ---@param root string|nil
  local function deps(cwd, bufname, root)
    return {
      cwd = function()
        return cwd
      end,
      bufname = function()
        return bufname
      end,
      root = function()
        return root
      end,
    }
  end

  it("project mode: the git root; without one, the cwd", function()
    local cwd, root = context.resolve("project", deps("/w/cwd", "/w/proj/src/a.lua", "/w/proj"))
    assert.equals("/w/proj", cwd)
    assert.equals("/w/proj", root)
    cwd, root = context.resolve("project", deps("/w/cwd", "/x/a.lua", nil))
    assert.equals("/w/cwd", cwd)
    assert.equals("/w/cwd", root)
  end)

  it("buffer mode: the buffer's directory, the root stays the project", function()
    local cwd, root = context.resolve("buffer", deps("/w/cwd", "/w/proj/src/a.lua", "/w/proj"))
    assert.equals("/w/proj/src", cwd)
    assert.equals("/w/proj", root)
  end)

  it("cwd mode: the cwd", function()
    local cwd = context.resolve("cwd", deps("/w/cwd", "/w/proj/src/a.lua", "/w/proj"))
    assert.equals("/w/cwd", cwd)
  end)

  it("ignores a buffer that is not a file (URI-like names, no name)", function()
    local cwd, root = context.resolve("buffer", deps("/w/cwd", "term://~/x//123:sh", nil))
    assert.equals("/w/cwd", cwd)
    assert.equals("/w/cwd", root)
    cwd = context.resolve("buffer", deps("/w/cwd", "", nil))
    assert.equals("/w/cwd", cwd)
  end)

  it("keeps a filesystem root intact", function()
    local cwd, root = context.resolve("cwd", deps("/", "", nil))
    assert.equals("/", cwd)
    assert.equals("/", root)
    cwd = context.resolve("cwd", deps("C:/", "", nil))
    assert.equals("C:/", cwd)
  end)

  it("reads the number out of a count; no count is no number and no error", function()
    assert.same({}, { context.number_for_count(nil) })
    assert.same({}, { context.number_for_count(0) })
    assert.equals(3, context.number_for_count(3))
    assert.equals(3, context.number_for_count(3.9))
    assert.equals(9999, context.number_for_count(9999))
    assert.equals(9999, context.number_for_count(9999.5))
  end)

  it("the terminal with the cursor decides the project, not the cwd", function()
    local d = deps("/w/cwd", "term://~/x//123:sh", nil)
    -- Test double: the cursor is in a terminal of another project.
    ---@diagnostic disable-next-line: duplicate-set-field
    d.terminal = function()
      return "/w/other"
    end
    for _, mode in ipairs({ "project", "buffer", "cwd" }) do
      assert.same({ "/w/other", "/w/other" }, { context.resolve(mode, d) }, mode)
    end
    -- Test double: its own project, the shell starts where the mode says.
    ---@diagnostic disable-next-line: duplicate-set-field
    d.terminal = function()
      return "/w/cwd"
    end
    assert.same({ "/w/cwd", "/w/cwd" }, { context.resolve("cwd", d) })
  end)

  it("work about a directory does not ask the terminal with the cursor", function()
    local real = context.from_editor()
    vim.b[context.BUFFER_VAR] = { root = "/w/other" }
    assert.equals("/w/other", real.terminal())
    local root = context.at("/", function() -- (no repository there)
      return real.terminal(), nil
    end)
    assert.is_nil(root)
    assert.equals("/w/other", real.terminal())
    vim.b[context.BUFFER_VAR] = nil
    assert.is_nil(real.terminal())
  end)

  it("refuses a count that is no number from 0 to 9999, with a reason", function()
    for _, bad in ipairs({ "3", -1, 0 / 0, math.huge, 10000, 10001, 12345, {}, true }) do
      -- Deliberately wrong types: the case checks the guard.
      ---@diagnostic disable-next-line: param-type-mismatch
      local number, err = context.number_for_count(bad)
      assert.is_nil(number, vim.inspect(bad))
      assert.truthy(err:find("count must be a number from 1 to 9999", 1, true), vim.inspect(bad))
    end
  end)

  describe("the key is canonical, the start directory is the user's own spelling", function()
    -- A link to /real/proj: the user is in /link/proj, the registry has to see /real/proj.
    local function linked(cwd, bufname, root)
      local d = deps(cwd, bufname, root)
      d.key = function(path)
        return (path:gsub("^/link/", "/real/"))
      end
      return d
    end

    it("project mode starts in the project root as the user reaches it", function()
      local cwd, root = context.resolve("project", linked("/link/proj", "", "/link/proj"))
      assert.equals("/link/proj", cwd)
      assert.equals("/real/proj", root)
    end)

    it("cwd mode starts in the cwd as spelled and keys it canonically", function()
      local cwd, root = context.resolve("cwd", linked("/link/proj/src", "", "/link/proj"))
      assert.equals("/link/proj/src", cwd)
      assert.equals("/real/proj", root)
    end)

    it("buffer mode starts in the buffer's directory as spelled", function()
      local cwd, root =
        context.resolve("buffer", linked("/link/proj", "/link/proj/src/a.lua", "/link/proj"))
      assert.equals("/link/proj/src", cwd)
      assert.equals("/real/proj", root)
    end)

    it("two spellings of one project share one key", function()
      local _, via_link = context.resolve("project", linked("/link/proj", "", "/link/proj"))
      local _, via_real = context.resolve("project", linked("/real/proj", "", "/real/proj"))
      assert.equals(via_real, via_link)
    end)

    it("without a key function the root is the directory as given", function()
      local _, root = context.resolve("project", deps("/w/proj", "", "/w/proj"))
      assert.equals("/w/proj", root)
    end)
  end)

  describe("a directory named by the caller (resolve_dir)", function()
    ---@param cwd string
    ---@param root string|nil
    ---@param dirs string[] The directories that exist
    local function dir_deps(cwd, root, dirs)
      local d = deps(cwd, "", root)
      d.isdir = function(path)
        return vim.list_contains(dirs, path)
      end
      return d
    end

    it(
      "a folder below the project starts there, belongs to the project, is named by its path",
      function()
        local cwd, root, folder = context.resolve_dir(
          "/w/proj/docs/api",
          dir_deps("/w/cwd", "/w/proj", { "/w/proj/docs/api" })
        )
        assert.equals("/w/proj/docs/api", cwd)
        assert.equals("/w/proj", root)
        assert.equals("docs/api/", folder)
      end
    )

    it("the project root itself has no folder name: it is the project's own terminal", function()
      local cwd, root, folder =
        context.resolve_dir("/w/proj", dir_deps("/w/cwd", "/w/proj", { "/w/proj" }))
      assert.equals("/w/proj", cwd)
      assert.equals("/w/proj", root)
      assert.is_nil(folder)
    end)

    it("without a project above it the directory is its own project", function()
      local cwd, root, folder =
        context.resolve_dir("/w/plain/sub", dir_deps("/w/cwd", nil, { "/w/plain/sub" }))
      assert.equals("/w/plain/sub", cwd)
      assert.equals("/w/plain/sub", root)
      assert.is_nil(folder)
    end)

    it("without a git root a folder of the editor's project belongs to that project", function()
      local d = dir_deps("/w/plain", nil, { "/w/plain", "/w/plain/sub/deep" })
      local cwd, root, folder = context.resolve_dir("/w/plain/sub/deep", d)
      assert.equals("/w/plain/sub/deep", cwd)
      assert.equals("/w/plain", root)
      assert.equals("sub/deep/", folder)
      cwd, root, folder = context.resolve_dir("/w/plain", d)
      assert.equals("/w/plain", cwd)
      assert.equals("/w/plain", root)
      assert.is_nil(folder)
      -- a name that only starts like the project is not below it
      d = dir_deps("/w/plain", nil, { "/w/plain-other" })
      cwd, root, folder = context.resolve_dir("/w/plain-other", d)
      assert.equals("/w/plain-other", cwd)
      assert.equals("/w/plain-other", root)
      assert.is_nil(folder)
    end)

    it(
      "a relative directory is read from the cwd, `..` and a trailing slash are resolved",
      function()
        local d = dir_deps("/w/proj", "/w/proj", { "/w/proj/docs", "/w/proj/lua" })
        local cwd, _, folder = context.resolve_dir("docs", d)
        assert.equals("/w/proj/docs", cwd)
        assert.equals("docs/", folder)
        cwd, _, folder = context.resolve_dir("docs/../lua/", d)
        assert.equals("/w/proj/lua", cwd)
        assert.equals("lua/", folder)
        -- a backslash separates only where the platform says so
        if vim.fn.has("win32") == 1 then
          cwd, _, folder = context.resolve_dir("\\w\\proj\\docs", d)
          assert.equals("/w/proj/docs", cwd)
          assert.equals("docs/", folder)
        end
      end
    )

    it("a folder name ends in a slash: it never is the default name or a count", function()
      local d = dir_deps("/w/proj", "/w/proj", { "/w/proj/main", "/w/proj/3" })
      local _, _, folder = context.resolve_dir("main", d)
      assert.equals("main/", folder)
      _, _, folder = context.resolve_dir("3", d)
      assert.equals("3/", folder)
    end)

    it("a `$` in the name is a character of the name, not a variable", function()
      vim.env.TERMINAL_SPEC_DIR = "/elsewhere"
      local cwd, _, folder = context.resolve_dir(
        "/w/proj/$TERMINAL_SPEC_DIR",
        dir_deps("/w/cwd", "/w/proj", { "/w/proj/$TERMINAL_SPEC_DIR" })
      )
      vim.env.TERMINAL_SPEC_DIR = nil
      assert.equals("/w/proj/$TERMINAL_SPEC_DIR", cwd)
      assert.equals("$TERMINAL_SPEC_DIR/", folder)
    end)

    it(
      "what is not a directory is refused and named as it was given, never replaced by the cwd",
      function()
        local cwd, err = context.resolve_dir("nope", dir_deps("/w/proj", "/w/proj", { "/w/proj" }))
        assert.is_nil(cwd)
        assert.equals("target.dir is not a directory: nope", err)
      end
    )

    it("what is no path at all is refused", function()
      for _, bad in ipairs({ "", 3, {}, true }) do
        local cwd, err = context.resolve_dir(bad, dir_deps("/w/proj", "/w/proj", { "/w/proj" }))
        assert.is_nil(cwd, vim.inspect(bad))
        assert.equals("target.dir must be a non-empty string", err)
      end
    end)

    it(
      "the key and the name are canonical, the start directory is the caller's spelling",
      function()
        local d = dir_deps("/w/cwd", "/link/proj", { "/link/proj/src", "/real/proj/src" })
        d.key = function(path)
          return (path:gsub("^/link/", "/real/"))
        end
        local cwd, root, folder = context.resolve_dir("/link/proj/src", d)
        assert.equals("/link/proj/src", cwd)
        assert.equals("/real/proj", root)
        assert.equals("src/", folder)
        -- the other spelling of the same folder is the same terminal
        d.root = function()
          return "/real/proj"
        end
        local _, root2, folder2 = context.resolve_dir("/real/proj/src", d)
        assert.equals(root, root2)
        assert.equals(folder, folder2)
      end
    )

    it("a project at the filesystem root names its folders without a leading slash", function()
      local _, root, folder = context.resolve_dir("/docs/api", dir_deps("/", "/", { "/docs/api" }))
      assert.equals("/", root)
      assert.equals("docs/api/", folder)
      _, root, folder = context.resolve_dir("C:/docs", dir_deps("C:/", "C:/", { "C:/docs" }))
      assert.equals("C:/", root)
      assert.equals("docs/", folder)
    end)

    it("a folder whose real path leaves the project is named by its last component", function()
      local d = dir_deps("/w/cwd", "/w/proj", { "/w/proj/out" })
      d.key = function(path)
        return (path:gsub("^/w/proj/out", "/elsewhere/build"))
      end
      local cwd, root, folder = context.resolve_dir("/w/proj/out", d)
      assert.equals("/w/proj/out", cwd)
      assert.equals("/w/proj", root)
      assert.equals("build/", folder)
    end)
  end)
end)

describe("terminal.backends", function()
  it("detect: native is always last, specific signals come first", function()
    assert.same({ "native" }, backends.detect({}))
    assert.same({ "wezterm", "native" }, backends.detect({ WEZTERM_PANE = "0" }))
    assert.same({ "tmux", "native" }, backends.detect({ TMUX = "/tmp/tmux-1/default,1,0" }))
    assert.same(
      { "tmux", "wezterm", "native" },
      backends.detect({ TMUX = "x", WEZTERM_PANE = "0" })
    )
  end)

  it("detect: empty strings are not signals", function()
    assert.same({ "native" }, backends.detect({ TMUX = "", WEZTERM_PANE = "" }))
  end)

  it("resolve auto and native: terminals stay native, even inside a multiplexer", function()
    local env = { WEZTERM_PANE = "0", TMUX = "x" }
    local reg = { native = true, wezterm = true, tmux = true }
    assert.equals("native", (backends.resolve("auto", env, reg)))
    assert.equals("native", (backends.resolve("native", env, reg)))
    assert.equals("wezterm", (backends.resolve("wezterm", env, reg)))
  end)

  it("resolve: a named backend that is not registered falls back to native with a note", function()
    local name, note = backends.resolve("tmux", {}, { native = true })
    assert.equals("native", name)
    assert.truthy(note:find("tmux", 1, true))
  end)

  it("resolve: a named backend that is registered wins without a note", function()
    local name, note = backends.resolve("native", {}, { native = true })
    assert.equals("native", name)
    assert.is_nil(note)
  end)
end)
