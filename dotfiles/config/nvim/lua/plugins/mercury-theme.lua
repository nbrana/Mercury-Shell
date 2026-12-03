-- Mercury: the colour scheme follows the shell's theme. bin/mercury-theme-set writes this spec
-- (aether.nvim with the theme's colours); it is read when Neovim starts.
local file = vim.fn.expand("~/.config/mercury/theme/neovim.lua")
if vim.uv.fs_stat(file) then
  return dofile(file)
end
return {}
