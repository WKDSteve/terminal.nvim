---@module 'terminal.core.send_queue'
--- Deliveries to multiplexer panes, one at a time, in the order they were asked for.
---
--- Each `send` to a pane is a process of its own (`tmux send-keys`, `wezterm cli send-text`). Started
--- side by side they could reach the pane in any order, so the next one starts when the one before it
--- is over, successful or not.

local M = {}

---@alias Terminal.SendJob fun(done: fun())  Calls `done` when it is over; a raising job counts as over

---@type Terminal.SendJob[]
local waiting = {}
local busy = false

local function step()
  if busy then
    return
  end
  local job = table.remove(waiting, 1)
  if not job then
    return
  end
  busy = true
  local over = false
  local function done()
    if over then
      return
    end
    over = true
    busy = false
    step()
  end
  local ok, err = pcall(job, done)
  if not ok then
    require("terminal.notify").warn("send: " .. tostring(err))
    done()
  end
end

---@class Terminal.SendPlace
---@field win integer
---@field buf integer

---@internal
---@param win integer
---@return boolean
local function is_float(win)
  return vim.api.nvim_win_get_config(win).relative ~= ""
end

--- Where a text is sent from: the current window and its buffer. A prompt, a picker or the cheatsheet
--- asks from a float that closes right after; then it is the window the float was entered from.
---@return Terminal.SendPlace|nil place # nil: only floats, nothing to compare with later
function M.place()
  local win = vim.api.nvim_get_current_win()
  if is_float(win) then
    win = vim.fn.win_getid(vim.fn.winnr("#"))
    if win == 0 or is_float(win) then
      return nil
    end
  end
  return { win = win, buf = vim.api.nvim_win_get_buf(win) }
end

--- Whether that window is still there and shows the same buffer. The cursor may be elsewhere.
---@param place Terminal.SendPlace|nil
---@return boolean
function M.kept(place)
  return place == nil
    or (vim.api.nvim_win_is_valid(place.win) and vim.api.nvim_win_get_buf(place.win) == place.buf)
end

--- Whether nothing is under way and nothing waits.
---@return boolean
function M.idle()
  return not busy and #waiting == 0
end

--- Run `job` after the ones already waiting; at once when there is none.
---@param job Terminal.SendJob
function M.push(job)
  waiting[#waiting + 1] = job
  step()
end

return M
