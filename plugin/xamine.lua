if vim.g.loaded_xamine then
  return
end
vim.g.loaded_xamine = true

if vim.fn.has('nvim-0.10') == 0 then
  vim.notify('xamine: requires Neovim 0.10+', vim.log.levels.WARN)
  return
end

vim.api.nvim_create_user_command('Xamine', function(o)
  local xamine = require('xamine')
  xamine.init()
  xamine.command(o)
end, {
  nargs = '*',
  range = true,
  desc = 'Code review comments',
  complete = function(...)
    return require('xamine').complete(...)
  end,
})
