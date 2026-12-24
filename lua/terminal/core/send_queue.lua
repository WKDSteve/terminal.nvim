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
