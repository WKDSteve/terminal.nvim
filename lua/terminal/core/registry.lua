---@module 'terminal.core.registry'
--- The set of terminals terminal.nvim knows about, keyed by `<root>::<name>`.
---
--- An instance (`Registry.new()`) holds the state; there is no module-level table, so specs and
--- parallel setups cannot leak into each other. Pure Lua: no `vim.*` calls.
---
--- Every terminal has a **number** in its project: the default terminal is always 1, any other gets
--- the smallest free number from 2 up when it is added and keeps it until it is removed. Numbers do
--- not move up when one becomes free; a free one is given again.

local M = {}

--- The largest number a terminal can have: the clicks in the bar take 10001 and up for themselves.
M.MAX_NUMBER = 9999

---@class Terminal.Registry
---@field private items table<string, Terminal.Handle>
---@field private order string[]
---@field private default_name string The name that has number 1 in every project
---@field private clock integer Counts the uses, see `touch`
---@field on_change? fun() Called when a terminal came or went or the numbers changed
local Registry = {}
Registry.__index = Registry

--- The id a terminal gets: project root plus name.
---@param root string
---@param name string
---@return string
function M.make_id(root, name)
  return root .. "::" .. name
end

--- The number a name spells ("3"), nil for any other name. Four digits at most (`MAX_NUMBER`), as in
--- `:Terminal open 3`: a date is a name.
---@param name string
---@return integer|nil
function M.spelled(name)
  local digits = name:match("^[1-9]%d?%d?%d?$")
  return digits and tonumber(digits) --[[@as integer|nil]]
end

---@param default_name? string The terminal that is number 1 in its project (default "main")
---@return Terminal.Registry
function M.new(default_name)
  return setmetatable(
    { items = {}, order = {}, default_name = default_name or "main", clock = 0 },
    Registry
  )
end

---@internal
--- The number for the terminal `name` of `root`: 1 for the default terminal and for no other;
--- otherwise `wanted` when it is free and not above `MAX_NUMBER`, the number a name like "3" spells when that is free, else the
--- smallest free one from 2 up.
---@param root string
---@param name string
---@param wanted? integer
---@return integer
function Registry:number_for(root, name, wanted)
  if name == self.default_name then
    return 1
  end
  local id = M.make_id(root, name)
  local taken = {}
  for _, h in pairs(self.items) do
    if h.root == root and h.id ~= id and h.number then
      taken[h.number] = true
    end
  end
  for _, n in ipairs({ wanted or 0, M.spelled(name) or 0 }) do
    if n >= 2 and n <= M.MAX_NUMBER and n % 1 == 0 and not taken[n] then
      return n
    end
  end
  local n = 2
  while taken[n] do
    n = n + 1
  end
  return n
end

--- The smallest free number of a project from 2 up: what the next new terminal gets.
---@param root string
---@return integer
function Registry:free_number(root)
  return self:number_for(root, "")
end

--- Add or replace a terminal and give it its number. `handle.number` is the number it asks for (one
--- that is started again, one of a session); a replaced terminal hands its number on.
---@param handle Terminal.Handle
---@return nil
function Registry:add(handle)
  local before = self.items[handle.id]
  if before == nil then
    self.order[#self.order + 1] = handle.id
  end
  handle.number =
    self:number_for(handle.root, handle.name, handle.number or (before and before.number))
  self.items[handle.id] = handle
  self:changed()
end

--- Give a terminal another name; its number and its place stay. The caller has checked that the name is free.
---@param handle Terminal.Handle
---@param name string
---@return nil
function Registry:rename(handle, name)
  local old = handle.id
  local new = M.make_id(handle.root, name)
  self.items[old] = nil
  for i, id in ipairs(self.order) do
    if id == old then
      self.order[i] = new
    end
  end
  handle.id, handle.name = new, name
  self.items[new] = handle
  self:changed()
end

---@internal
---@return nil
function Registry:changed()
  if self.on_change then
    self.on_change()
  end
end

--- Set the name that has number 1. A terminal that held the 1 under the earlier name gets a free
--- number, and one that is called `name` already becomes number 1.
---@param name string
---@return nil
function Registry:set_default(name)
  if name == self.default_name then
    return
  end
  self.default_name = name
  local former = {}
  for _, h in ipairs(self:list()) do
    if h.name == name then
      h.number = 1
    elseif h.number == 1 then
      former[#former + 1] = h
    end
  end
  for _, h in ipairs(former) do
    h.number = self:number_for(h.root, h.name, nil)
  end
  self:changed()
end

--- Note that `handle` was used (has the focus) just now.
---@param handle Terminal.Handle
---@return nil
function Registry:touch(handle)
  self.clock = self.clock + 1
  handle.used = self.clock
end

--- The terminals of a project by when they were used, the latest first; those that never had the
--- focus follow in the order of their numbers.
---@param root string
---@return Terminal.Handle[]
function Registry:by_use(root)
  local out = self:list(root)
  table.sort(out, function(a, b)
    local ua, ub = a.used or 0, b.used or 0
    if ua ~= ub then
      return ua > ub
    end
    return a.number < b.number
  end)
  return out
end

--- The terminals of a project in the order of their numbers.
---@param root string
---@return Terminal.Handle[]
function Registry:by_number(root)
  local out = self:list(root)
  table.sort(out, function(a, b)
    return a.number < b.number
  end)
  return out
end

--- The terminal with number `number` in a project.
---@param root string
---@param number integer
---@return Terminal.Handle|nil
function Registry:find_number(root, number)
  for _, h in pairs(self.items) do
    if h.root == root and h.number == number then
      return h
    end
  end
  return nil
end

--- The name a new terminal with number `number` gets: the default name for 1, else the number
--- itself, or `3-2`, `3-3`, ... while a terminal called "3" has another number.
---@param root string
---@param number integer
---@return string
function Registry:name_for(root, number)
  if number == 1 then
    return self.default_name
  end
  local base = ("%d"):format(number)
  local name, i = base, 1
  while self:find(root, name) do
    i = i + 1
    name = ("%s-%d"):format(base, i)
  end
  return name
end

---@param id string
---@return Terminal.Handle|nil
function Registry:get(id)
  return self.items[id]
end

---@param root string
---@param name string
---@return Terminal.Handle|nil
function Registry:find(root, name)
  return self.items[M.make_id(root, name)]
end

--- The terminal that owns a buffer (native backend).
---@param bufnr integer
---@return Terminal.Handle|nil
function Registry:find_by_buf(bufnr)
  for _, h in pairs(self.items) do
    if h.bufnr == bufnr then
      return h
    end
  end
  return nil
end

---@param id string
---@return Terminal.Handle|nil removed
function Registry:remove(id)
  local h = self.items[id]
  if h == nil then
    return nil
  end
  self.items[id] = nil
  for i, v in ipairs(self.order) do
    if v == id then
      table.remove(self.order, i)
      break
    end
  end
  self:changed()
  return h
end

--- All terminals in creation order, optionally only those of one project root.
---@param root? string
---@return Terminal.Handle[]
function Registry:list(root)
  local out = {}
  for _, id in ipairs(self.order) do
    local h = self.items[id]
    if h and (root == nil or h.root == root) then
      out[#out + 1] = h
    end
  end
  return out
end

---@return integer
function Registry:count()
  return #self.order
end

return M
