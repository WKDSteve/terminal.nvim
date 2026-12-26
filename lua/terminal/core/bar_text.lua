---@module 'terminal.core.bar_text'
--- What the bar of a terminal window says, fitted into a width: pure text, no window is touched.
---
--- `─ main ───────── 1  [2]  3*  4x  + ─`: the name on the left, the numbers of the project's
--- terminals on the right. What does not fit goes in this order: the hints, the end of the name, the
--- numbers far from the active one until it stands alone, then the name (its room goes to the numbers
--- around the active one), and at last all but the active number.

local M = {}

--- Cells a shortened name keeps at least ("mai…"), as long as there is a name.
local NAME_MIN = 4

---@param text string
---@return integer cells
local function width_of(text)
  return vim.fn.strdisplaywidth(text)
end

--- A name fit for one line: a terminal can be called anything, a line break or an escape sequence has no
--- business in a frame.
---@param text string
---@return string
function M.clean(text)
  return (text:gsub("%c", " "))
end

--- `text` in at most `cells` cells, with `ellipsis` at its end when something is cut off.
---@param text string
---@param cells integer
---@param ellipsis string
---@return string
function M.shorten(text, cells, ellipsis)
  if width_of(text) <= cells then
    return text
  end
  local room = cells - width_of(ellipsis)
  local out = ""
  for i = 0, vim.fn.strchars(text, true) - 1 do
    local more = out .. vim.fn.strcharpart(text, i, 1, true)
    if width_of(more) > room then
      break
    end
    out = more
  end
  return out .. ellipsis
end

---@internal
--- The text of one number with its sign.
---@param tab Terminal.BarTab
---@param symbols Terminal.TabSymbols
---@return Terminal.BarPart
local function tab_part(tab, symbols)
  local sign = tab.state == "exited" and symbols.exited
    or tab.state == "output" and symbols.output
    or tab.state == "pane" and symbols.pane
    or ""
  local text = tostring(tab.number) .. sign
  if tab.active then
    text = symbols.active_left .. text .. symbols.active_right
  end
  local kind = tab.active and "active" or tab.state or "number"
  return { text = text, kind = kind, number = tab.number }
end

---@internal
---@param parts Terminal.BarPart[]
---@return integer
local function total(parts)
  local sum = 0
  for _, part in ipairs(parts) do
    sum = sum + width_of(part.text)
  end
  return sum
end

---@internal
--- `parts` with `gap` between them.
---@param parts Terminal.BarPart[]
---@param gap string
---@return Terminal.BarPart[]
local function spaced(parts, gap)
  local out = {}
  for i, part in ipairs(parts) do
    if i > 1 then
      out[#out + 1] = { text = gap, kind = "gap" }
    end
    out[#out + 1] = part
  end
  return out
end

---@internal
--- The numbers around the active one that fit into `room`, with a sign on each side where some are left
--- out: "‹ 4 [5] 6* ›". Only the active one when no neighbour fits; nil when not even that does.
---@param tabs Terminal.BarPart[]
---@param active integer Index into `tabs`
---@param room integer
---@param symbols Terminal.TabSymbols
---@return Terminal.BarPart[]|nil
local function around(tabs, active, room, symbols)
  ---@param first integer
  ---@param last integer
  ---@return Terminal.BarPart[]
  local function slice(first, last)
    local out = {}
    if first > 1 then
      out[#out + 1] = { text = symbols.left, kind = "gap" }
    end
    for i = first, last do
      out[#out + 1] = tabs[i]
    end
    if last < #tabs then
      out[#out + 1] = { text = symbols.right, kind = "gap" }
    end
    return spaced(out, " ")
  end
  local first, last = active, active
  local best = slice(first, last)
  if total(best) > room then
    best = { tabs[active] }
    return total(best) <= room and best or nil
  end
  -- One more on either side in turn, as long as one of them fits.
  local left = true
  local stuck = 0
  while stuck < 2 do
    local f = left and first - 1 or first
    local l = left and last or last + 1
    local wider = f >= 1 and l <= #tabs and slice(f, l)
    if wider and total(wider) <= room then
      first, last, best, stuck = f, l, wider, 0
    else
      stuck = stuck + 1
    end
    left = not left
  end
  return best
end

--- Fit the bar into `width` cells. The result is exactly that wide.
---@param opts Terminal.BarTextOpts
---@return Terminal.BarPart[]
function M.fit(opts)
  local width, symbols, fill = opts.width, opts.symbols, opts.fill
  local tabs, active = {}, 1
  for i, tab in ipairs(opts.tabs) do
    tabs[i] = tab_part(tab, symbols)
    if tab.active then
      active = i
    end
  end
  local name = opts.name and M.clean(opts.name) or ""
  if not name:find("%S") then
    name = ""
  end

  -- A stroke, the name, at least one stroke, the numbers, a stroke; both with a blank on each side.
  ---@param shown string
  ---@return integer
  local function room_beside(shown)
    return width - 4 - (shown ~= "" and width_of(shown) + 3 or 0)
  end

  ---@param shown string
  ---@param right Terminal.BarPart[]|nil
  ---@return Terminal.BarPart[]
  local function build(shown, right)
    local parts = {}
    local function add(text, kind)
      if text ~= "" then
        parts[#parts + 1] = { text = text, kind = kind }
      end
    end
    local used = 0
    if shown ~= "" then
      add(fill, "fill")
      add(" " .. shown .. " ", "name")
      used = width_of(shown) + 3
    end
    if not right or #right == 0 then
      add(fill:rep(width - used), "fill")
      return parts
    end
    local rest = width - used - total(right)
    local tail = rest >= 3 and 1 or 0
    local pad = rest >= 2 and " " or ""
    add(fill:rep(rest - tail - 2 * #pad), "fill")
    add(pad, "gap")
    vim.list_extend(parts, right)
    add(pad, "gap")
    add(fill:rep(tail), "fill")
    return parts
  end

  if #tabs == 0 then
    local room = width - 4
    return build(room >= 1 and M.shorten(name, room, symbols.ellipsis) or "", nil)
  end

  local all = spaced(tabs, "  ")
  if opts.hints and #opts.hints > 0 then
    local with_hints = vim.list_extend({}, all)
    with_hints[#with_hints + 1] = { text = "  ", kind = "gap" }
    vim.list_extend(with_hints, spaced(opts.hints, " "))
    if total(with_hints) <= room_beside(name) then
      return build(name, with_hints)
    end
  end
  if total(all) <= room_beside(name) then
    return build(name, all)
  end
  if name ~= "" then
    local room = width - 7 - total(all)
    if room >= NAME_MIN then
      return build(M.shorten(name, room, symbols.ellipsis), all)
    end
    -- The shortest name beside the numbers around the active one, or beside that one alone: the name
    -- and the active terminal stay in sight.
    local short = M.shorten(name, NAME_MIN, symbols.ellipsis)
    local some = around(tabs, active, room_beside(short), symbols)
    if some then
      return build(short, some)
    end
  end
  if total(all) <= width - 4 then
    return build("", all)
  end
  return build("", around(tabs, active, width - 4, symbols) or around(tabs, active, width, symbols))
end

return M
