-- Review files: <root>/<dir>/<name>.json, plus <dir>/.active naming the
-- review that was last open.
local M = {}

local dirname = '.xamine'

function M.configure(dir)
  dirname = dir
end

function M.valid_name(name)
  return type(name) == 'string' and name:match('^[%w][%w._-]*$') ~= nil
end

local function dir(root)
  return root .. '/' .. dirname
end

local function file(root, name)
  return dir(root) .. '/' .. name .. '.json'
end

function M.exists(root, name)
  return vim.fn.filereadable(file(root, name)) == 1
end

function M.list(root)
  local names = {}
  for _, f in ipairs(vim.fn.glob(dir(root) .. '/*.json', true, true)) do
    names[#names + 1] = vim.fn.fnamemodify(f, ':t:r')
  end
  table.sort(names)
  return names
end

function M.read(root, name)
  local f = file(root, name)
  if vim.fn.filereadable(f) == 0 then
    return nil, 'no review named ' .. name
  end
  local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(f), '\n'))
  if not ok or type(data) ~= 'table' then
    return nil, 'invalid review file: ' .. f
  end
  data.comments = data.comments or {}
  return data
end

function M.write(root, name, data)
  vim.fn.mkdir(dir(root), 'p')
  local ok, err = pcall(vim.fn.writefile, { vim.json.encode(data) }, file(root, name))
  if not ok then
    return nil, err
  end
  return true
end

function M.remove(root, name)
  return vim.fn.delete(file(root, name)) == 0
end

function M.rename(root, from, to)
  return vim.fn.rename(file(root, from), file(root, to)) == 0
end

function M.get_active(root)
  local f = dir(root) .. '/.active'
  if vim.fn.filereadable(f) == 1 then
    local name = vim.fn.readfile(f)[1]
    if name and M.exists(root, name) then
      return name
    end
  end
end

function M.set_active(root, name)
  local f = dir(root) .. '/.active'
  if name then
    vim.fn.mkdir(dir(root), 'p')
    vim.fn.writefile({ name }, f)
  else
    vim.fn.delete(f)
  end
end

return M
