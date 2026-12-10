-- Headless tests. Run with:
--   nvim --headless -u NONE -l tests/run.lua
-- The rediff integration tests use ../rediff.nvim (or $REDIFF) when present.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local rediff_dir = vim.env.REDIFF or vim.fn.fnamemodify(root .. '/../rediff.nvim', ':p'):gsub('/$', '')
vim.opt.runtimepath:prepend(root)
vim.cmd('runtime plugin/xamine.lua')

local xamine = require('xamine')
local comments = require('xamine.comments')
xamine.setup()
vim.notify = function(msg, level)
  if level and level >= vim.log.levels.ERROR then
    error(msg)
  end
end

local failures, passed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print('ok   ' .. name)
  else
    failures = failures + 1
    print('FAIL ' .. name .. '\n     ' .. tostring(err))
  end
end

local function eq(a, b, msg)
  if not vim.deep_equal(a, b) then
    error(('%s: expected %s, got %s'):format(msg or 'eq', vim.inspect(b), vim.inspect(a)), 2)
  end
end

local function sh(dir, cmd)
  local out = vim.fn.system('cd ' .. vim.fn.shellescape(dir) .. ' && ' .. cmd)
  assert(vim.v.shell_error == 0, cmd .. ': ' .. out)
  return out
end

local repo = vim.fn.tempname()
vim.fn.mkdir(repo, 'p')
sh(repo, 'git init -q -b main && git config user.email t@t && git config user.name t')
vim.fn.writefile({ 'one', 'two', 'three', 'four', 'five', 'six' }, repo .. '/a.txt')
vim.fn.writefile({ 'alpha', 'beta' }, repo .. '/b.txt')
sh(repo, 'git add . && git commit -qm v1 && git checkout -qb feat/login')
vim.cmd('cd ' .. repo)
vim.cmd('edit a.txt')
local buf = vim.api.nvim_get_current_buf()

local function review_file(name)
  return vim.json.decode(table.concat(vim.fn.readfile(repo .. '/.xamine/' .. name .. '.json'), '\n'))
end

local function marks(b)
  return vim.api.nvim_buf_get_extmarks(b or buf, comments.ns, 0, -1, { details = true })
end

local function float_win()
  return vim.api.nvim_win_get_config(0).relative ~= '' and vim.api.nvim_get_current_win() or nil
end

test('first comment starts a review named after the branch', function()
  assert(not xamine.review)
  vim.cmd('2Xamine comment needs a test')
  eq(xamine.review.name, 'feat-login')
  eq(xamine.review.ref, 'HEAD')
  eq(xamine.review.branch, 'feat/login')
  eq(#marks(), 2)
  local data = review_file('feat-login')
  eq(#data.comments, 1)
  eq({ data.comments[1].file, data.comments[1].start, data.comments[1].text }, { 'a.txt', 2, 'needs a test' })
  eq(vim.fn.readfile(repo .. '/.xamine/.active'), { 'feat-login' })
end)

test('comments track edits and are saved on write', function()
  vim.cmd('4,5Xamine comment range')
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, { 'zero' })
  vim.cmd('silent write')
  local data = review_file('feat-login')
  eq(vim.tbl_map(function(c)
    return { c.start, c['end'] }
  end, data.comments), { { 3, 3 }, { 5, 6 } })
end)

test('multi-line comment via editor', function()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd('Xamine comment')
  assert(float_win(), 'editor should be focused')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'line one', '', 'line three', '' })
  vim.api.nvim_feedkeys(vim.keycode('<C-s>'), 'x', false)
  assert(not float_win())
  eq(comments.at(buf, 1).text, 'line one\n\nline three')
  vim.cmd('Xamine edit')
  eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), { 'line one', '', 'line three' })
  vim.cmd('stopinsert')
  vim.api.nvim_feedkeys('q', 'x', false)
  eq(comments.at(buf, 1).text, 'line one\n\nline three')
  vim.cmd('Xamine delete')
  eq(comments.count(), 2)
end)

test('a second review starts empty; switching restores comments', function()
  vim.cmd('Xamine new second main')
  eq(xamine.review.name, 'second')
  eq(xamine.review.ref, 'main')
  eq(comments.count(), 0)
  eq(#marks(), 0)
  vim.cmd('3Xamine comment only in second')
  vim.cmd('Xamine open feat-login')
  eq(comments.count(), 2)
  eq(comments.at(buf, 3).text, 'needs a test')
  vim.cmd('Xamine open second')
  eq(comments.count(), 1)
  eq(comments.at(buf, 3).text, 'only in second')
end)

test('show/hide keeps comments', function()
  vim.cmd('Xamine hide')
  eq(#marks(), 0)
  eq(comments.count(), 1)
  vim.cmd('Xamine show')
  eq(#marks(), 2)
end)

test('close hides comments and forgets the active review', function()
  vim.cmd('Xamine close')
  assert(not xamine.review)
  eq(#marks(), 0)
  eq(vim.fn.filereadable(repo .. '/.xamine/.active'), 0)
  vim.cmd('Xamine open feat-login')
end)

test('a fresh nvim reopens the last active review', function()
  local script = vim.fn.tempname() .. '.lua'
  vim.fn.writefile({
    'vim.opt.runtimepath:prepend(' .. vim.inspect(root) .. ')',
    "vim.cmd('runtime plugin/xamine.lua')",
    "require('xamine').setup()",
    "vim.cmd('edit a.txt')",
    "local x = require('xamine')",
    "io.stdout:write(x.review.name .. ' ' .. require('xamine.comments').count() .. ' ' .. #vim.api.nvim_buf_get_extmarks(0, require('xamine.comments').ns, 0, -1, {}))",
    "vim.cmd('qall!')",
  }, script)
  local out = vim.fn.system({ vim.v.progpath, '--headless', '-u', 'NONE', '-c', 'cd ' .. repo, '-c', 'luafile ' .. script })
  eq(vim.trim(out), 'feat-login 2 4')
end)

test('rename, clear and remove', function()
  vim.cmd('Xamine rename login')
  eq(xamine.review.name, 'login')
  eq(vim.fn.filereadable(repo .. '/.xamine/feat-login.json'), 0)
  eq(#review_file('login').comments, 2)
  xamine.clear(true)
  eq(comments.count(), 0)
  eq(#review_file('login').comments, 0)
  xamine.remove('second', true)
  eq(vim.fn.filereadable(repo .. '/.xamine/second.json'), 0)
  eq(xamine.review.name, 'login')
  xamine.remove('login', true)
  assert(not xamine.review)
  eq(require('xamine.store').list(repo), {})
end)

test('panel: header, entries across files, jump, delete', function()
  vim.cmd('Xamine new panel-test')
  vim.cmd('2Xamine comment in a')
  vim.cmd('edit b.txt')
  vim.cmd('1,2Xamine comment in b')
  vim.cmd('edit a.txt')
  local file_win = vim.api.nvim_get_current_win()
  vim.cmd('Xamine panel')
  local pwin = vim.api.nvim_get_current_win()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  eq(lines, { 'panel-test · HEAD', 'a.txt', '  2        in a', 'b.txt', '  1-2      in b' })
  vim.api.nvim_win_set_cursor(pwin, { 5, 0 })
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
  eq(vim.api.nvim_get_current_win(), file_win)
  eq(vim.fn.expand('%:t'), 'b.txt')
  eq(#marks(0), 2)
  vim.api.nvim_set_current_win(pwin)
  vim.api.nvim_win_set_cursor(pwin, { 3, 0 })
  vim.api.nvim_feedkeys('d', 'x', false)
  eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), { 'panel-test · HEAD', 'b.txt', '  1-2      in b' })
  vim.api.nvim_feedkeys('q', 'x', false)
  assert(not vim.api.nvim_win_is_valid(pwin))
  vim.cmd('edit a.txt')
end)

-- rediff integration -------------------------------------------------------

if vim.fn.isdirectory(rediff_dir) == 0 then
  print('skip rediff integration (no ' .. rediff_dir .. ')')
else
  vim.opt.runtimepath:prepend(rediff_dir)
  vim.cmd('runtime plugin/rediff.lua')
  local rediff = require('rediff')
  rediff.setup({ keymaps = false })

  test('rediff: new review takes the current diff ref', function()
    rediff.set_ref('main', { silent = true })
    vim.cmd('Xamine new against-main')
    eq(xamine.review.ref, 'main')
  end)

  test('rediff: opening a review switches the diff ref', function()
    rediff.set_ref('HEAD', { silent = true })
    vim.cmd('Xamine open panel-test')
    eq(rediff.get_ref(), 'HEAD')
    vim.cmd('Xamine open against-main')
    eq(rediff.get_ref(), 'main')
  end)

  test('rediff: follow_diff shows comments only with the diff on', function()
    xamine.config.follow_diff = true
    vim.cmd('3Xamine comment follows')
    eq(#marks(), 0)
    rediff.enable(buf, 'inline')
    eq(#marks(), 2)
    rediff.disable(buf)
    eq(#marks(), 0)
    xamine.config.follow_diff = false
    xamine.show(true)
    eq(#marks(), 2)
  end)

  test('rediff: panel jump turns the diff on', function()
    vim.cmd('enew')
    vim.cmd('Xamine panel')
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'x', false)
    eq(vim.fn.expand('%:t'), 'a.txt')
    assert(rediff.is_enabled(0))
    vim.cmd('Xamine panel')
  end)
end

print(('\n%d passed, %d failed'):format(passed, failures))
vim.fn.delete(repo, 'rf')
vim.cmd(failures > 0 and 'cquit 1' or 'qall!')
