local M = {}

local function run(dir, args)
  local cmd = { 'git', '-C', dir }
  vim.list_extend(cmd, args)
  local out = vim.fn.systemlist(cmd)
  return vim.v.shell_error == 0 and out[1] or nil
end

local function dir_of(path)
  return vim.fn.isdirectory(path) == 1 and path or vim.fn.fnamemodify(path, ':p:h')
end

function M.root(path)
  return run(dir_of(path), { 'rev-parse', '--show-toplevel' })
end

function M.branch(path)
  return run(dir_of(path), { 'symbolic-ref', '--quiet', '--short', 'HEAD' })
end

return M
