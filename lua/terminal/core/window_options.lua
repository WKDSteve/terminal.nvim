---@module 'terminal.core.window_options'
--- The configured options (`window_options`) of a terminal window. Set by the `TermOpen` autocommand,
--- and by the native backend when it shows a terminal again in a window that does not get them from
--- Neovim.

local M = {}

--- Set the configured options for the current window, local to it: they must not bleed into others.
---@param wo Terminal.WindowOptionsConfig `window_options` of the config
---@return nil
function M.set(wo)
  if not wo.enable then
    return
  end
  vim.opt_local.number = wo.number
  vim.opt_local.relativenumber = wo.relativenumber
  vim.opt_local.signcolumn = wo.signcolumn
  vim.opt_local.spell = wo.spell
  vim.opt_local.cursorline = wo.cursorline
end

return M
