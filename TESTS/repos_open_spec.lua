---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/repos_open_spec.lua -- on Windows and WSL the address of a CI run
-- goes to a program as one argument, never through one that reads it as command text (cmd.exe, wslview). Nothing is
-- started: the platform, `vim.system` and `jobstart` are replaced.

local URL = "https://example.com/ü?a=1&b=%20c#d"

---Run `fn` as on `os_name` ("windows"|"wsl"|"linux") and return the argv of what it started.
---@param os_name string
---@param fn fun()
---@return string[][]
local function started(os_name, fn)
  local seen = {}
  local real = {
    has = vim.fn.has,
    executable = vim.fn.executable,
    jobstart = vim.fn.jobstart,
    system = vim.system,
  }
  local names, saved = { "is_windows", "is_wsl", "is_macos" }, {}
  for _, name in ipairs(names) do
    saved[name] = package.loaded["lib.nvim.cross.platform." .. name]
    package.loaded["lib.nvim.cross.platform." .. name] = function()
      return name == "is_" .. os_name
    end
  end
  local flags =
    { win32 = os_name == "windows", wsl = os_name == "wsl", mac = false, macunix = false }
  vim.fn.has = function(feature)
    if flags[feature] ~= nil then
      return flags[feature] and 1 or 0
    end
    return real.has(feature)
  end
  vim.fn.executable = function()
    return 1
  end
  vim.fn.jobstart = function(argv)
    -- the program without its folder
    seen[#seen + 1] = vim.list_extend({ argv[1]:match("[^/\\]*$") }, argv, 2)
    return 1
  end
  vim.system = function(argv)
    seen[#seen + 1] = argv
    return { pid = 1 }
  end
  local ok, err = pcall(fn)
  vim.fn.has, vim.fn.executable, vim.fn.jobstart, vim.system =
    real.has, real.executable, real.jobstart, real.system
  for _, name in ipairs(names) do
    package.loaded["lib.nvim.cross.platform." .. name] = saved[name]
  end
  if not ok then
    error(err, 0)
  end
  return seen
end

dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/support/env.lua").isolate()

describe("terminal.repos.panel <CR>", function()
  it("hands the address of the run over unchanged", function()
    local panel = require("terminal.repos.panel")
    local runs = vim.json.encode({
      {
        databaseId = 9,
        status = "completed",
        conclusion = "success",
        name = "ci",
        headSha = "d",
        url = URL,
      },
    })
    for _, os_name in ipairs({ "windows", "wsl" }) do
      require("terminal.repos").reset()
      local buf = panel.open({
        timer = false,
        list = function()
          return { { root = "/r/alpha" } }
        end,
        collect = {
          has_gh = true,
          exec = function(argv, _, done)
            done(0, argv[1] == "gh" and runs or "## main\n", "")
          end,
        },
      })
      local enter = vim.api.nvim_buf_call(buf, function()
        return vim.fn.maparg("<CR>", "n", false, true).callback
      end)
      local seen = started(os_name, enter)
      panel.close()
      ---@diagnostic disable-next-line: undefined-field -- luassert
      assert.same({ { "rundll32.exe", "url.dll,FileProtocolHandler", URL } }, seen, os_name)
    end
  end)
end)
