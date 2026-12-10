local comments = require('xamine.comments')
local store = require('xamine.store')
local panel = require('xamine.panel')
local editor = require('xamine.editor')
local git = require('xamine.git')

local M = {}

M.config = {
  dir = '.xamine', -- reviews live in <repo>/<dir>/<name>.json
  follow_diff = false, -- only show comments where rediff's diff is on
  set_ref_on_open = true, -- switch rediff to the review's ref when opening it
  jump_enables_diff = true, -- turn rediff on when jumping from the panel
  panel = { position = 'right', width = 50, height = 12 }, -- 'right' | 'left' | 'bottom'
  comment = { width = 80, sign = '▍', prefix = '  » ' },
  keymaps = {
    comment = '<leader>xc',
    edit = '<leader>xe',
    delete = '<leader>xd',
    panel = '<leader>xp',
    reviews = '<leader>xl',
    new = '<leader>xn',
    toggle = '<leader>xh',
  },
}

-- Active review: { root, name, ref, branch, created } or nil.
M.review = nil
M.shown = true

-- Roots whose last active review was checked for on first use.
local checked = {}

local function notify(msg, level)
  vim.notify('xamine: ' .. msg, level or vim.log.levels.INFO)
end

local function cur_buf()
  return vim.api.nvim_get_current_buf()
end

-- rediff is optional; nil when not installed.
local function rediff()
  local ok, r = pcall(require, 'rediff')
  return ok and r or nil
end

local function root_of(path)
  return (path and path ~= '' and git.root(path)) or git.root(vim.fn.getcwd())
end

local function cur_root()
  local root = root_of(vim.api.nvim_buf_get_name(cur_buf()))
  if not root then
    notify('not inside a git repository', vim.log.levels.ERROR)
  end
  return root
end

local function is_file_buf(bufnr)
  return vim.bo[bufnr].buftype == '' and vim.api.nvim_buf_get_name(bufnr) ~= ''
end

local function visible(bufnr)
  if not (M.review and M.shown) then
    return false
  end
  if M.config.follow_diff then
    local r = rediff()
    return r ~= nil and r.is_enabled(bufnr)
  end
  return true
end

local function redraw()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      if visible(b) then
        comments.attach(b)
      else
        comments.hide(b)
      end
    end
  end
  panel.refresh()
end

local function persist()
  local r = M.review
  if not r then
    return
  end
  local ok, err = store.write(r.root, r.name, {
    version = 1,
    name = r.name,
    ref = r.ref,
    branch = r.branch,
    created = r.created,
    comments = comments.export(r.root),
  })
  if not ok then
    notify(err, vim.log.levels.ERROR)
  end
end

-- Reviews -------------------------------------------------------------------

function M.open(name, root, opts)
  root = root or cur_root()
  if not root then
    return
  end
  local data, err = store.read(root, name)
  if not data then
    return notify(err, vim.log.levels.ERROR)
  end
  if M.review then
    persist()
  end
  M.review = { root = root, name = name, ref = data.ref, branch = data.branch, created = data.created }
  checked[root] = true
  store.set_active(root, name)
  comments.import(root, data.comments)
  redraw()
  local r = rediff()
  if r and M.config.set_ref_on_open and data.ref and data.ref ~= r.get_ref() then
    r.set_ref(data.ref, { silent = true })
  end
  if not (opts and opts.silent) then
    notify(('opened review %s (%d comment(s)%s)'):format(name, comments.count(), data.ref and (', ' .. data.ref) or ''))
  end
end

function M.new(name, ref)
  local root = cur_root()
  if not root then
    return
  end
  if not store.valid_name(name) then
    return notify('invalid review name: ' .. tostring(name), vim.log.levels.ERROR)
  end
  if store.exists(root, name) then
    return notify('review exists: ' .. name, vim.log.levels.ERROR)
  end
  local r = rediff()
  ref = ref or (r and r.get_ref()) or 'HEAD'
  local ok, err = store.write(root, name, {
    version = 1,
    name = name,
    ref = ref,
    branch = git.branch(root),
    created = os.date('!%Y-%m-%dT%H:%M:%SZ'),
    comments = {},
  })
  if not ok then
    return notify(err, vim.log.levels.ERROR)
  end
  M.open(name, root, { silent = true })
  notify(('started review %s against %s'):format(name, ref))
end

function M.close()
  local r = M.review
  if not r then
    return notify('no active review')
  end
  persist()
  M.review = nil
  store.set_active(r.root, nil)
  comments.reset()
  redraw()
  notify('closed review ' .. r.name)
end

function M.remove(name, force)
  local root = cur_root()
  if not root then
    return
  end
  name = name or (M.review and M.review.name)
  if not name or not store.exists(root, name) then
    return notify('no review named ' .. tostring(name), vim.log.levels.ERROR)
  end
  if not force and vim.fn.confirm(('Delete review %s?'):format(name), '&Yes\n&No', 2) ~= 1 then
    return
  end
  if M.review and M.review.root == root and M.review.name == name then
    M.review = nil
    store.set_active(root, nil)
    comments.reset()
    redraw()
  end
  store.remove(root, name)
  notify('deleted review ' .. name)
end

function M.rename(name)
  local r = M.review
  if not r then
    return notify('no active review', vim.log.levels.WARN)
  end
  if not store.valid_name(name) or store.exists(r.root, name) then
    return notify('invalid or existing review name: ' .. tostring(name), vim.log.levels.ERROR)
  end
  store.rename(r.root, r.name, name)
  r.name = name
  store.set_active(r.root, name)
  persist()
  panel.refresh()
end

function M.clear(force)
  if not M.review then
    return notify('no active review', vim.log.levels.WARN)
  end
  if not force then
    local prompt = ('Delete all %d comment(s) in review %s?'):format(comments.count(), M.review.name)
    if vim.fn.confirm(prompt, '&Yes\n&No', 2) ~= 1 then
      return
    end
  end
  comments.reset()
  persist()
  panel.refresh()
end

local function suggested_name(root)
  local base = (git.branch(root) or 'review'):gsub('[^%w._-]', '-'):gsub('^[^%w]+', '')
  base = base ~= '' and base or 'review'
  local name, i = base, 2
  while store.exists(root, name) do
    name, i = base .. '-' .. i, i + 1
  end
  return name
end

function M.prompt_new()
  local root = cur_root()
  if not root then
    return
  end
  vim.ui.input({ prompt = 'Review name: ', default = suggested_name(root) }, function(name)
    if name and vim.trim(name) ~= '' then
      M.new(vim.trim(name))
    end
  end)
end

function M.pick()
  local root = cur_root()
  if not root then
    return
  end
  local items = {}
  for _, name in ipairs(store.list(root)) do
    local data = store.read(root, name) or { comments = {} }
    local active = M.review and M.review.root == root and M.review.name == name
    items[#items + 1] = {
      name = name,
      label = ('%s %s  (%s, %d comment(s))'):format(active and '●' or ' ', name, data.ref or '?', #data.comments),
    }
  end
  items[#items + 1] = { label = '+ New review…', new = true }
  vim.ui.select(items, {
    prompt = 'Reviews:',
    format_item = function(it)
      return it.label
    end,
  }, function(it)
    if not it then
      return
    elseif it.new then
      M.prompt_new()
    else
      M.open(it.name, root)
    end
  end)
end

-- Opens the last active review of the repo containing `path`, once per repo.
local function restore(path)
  if M.review then
    return
  end
  local root = root_of(path)
  if not root or checked[root] then
    return
  end
  checked[root] = true
  local name = store.get_active(root)
  if name then
    M.open(name, root, { silent = true })
  end
end

-- Comments ------------------------------------------------------------------

-- Makes sure a review is active for the current buffer's repo, starting one
-- named after the branch if needed.
local function ensure_review(bufnr)
  restore(vim.api.nvim_buf_get_name(bufnr))
  local root = root_of(vim.api.nvim_buf_get_name(bufnr))
  if not root then
    notify('not inside a git repository', vim.log.levels.ERROR)
    return false
  end
  if not M.review then
    M.new(suggested_name(root))
  end
  if not M.review or vim.fn.resolve(M.review.root) ~= vim.fn.resolve(root) then
    notify('file is outside the active review\'s repository', vim.log.levels.WARN)
    return false
  end
  return true
end

function M.comment(l1, l2, text)
  local bufnr = cur_buf()
  if not is_file_buf(bufnr) then
    return notify('not a file buffer', vim.log.levels.WARN)
  end
  l1 = l1 or vim.api.nvim_win_get_cursor(0)[1]
  l2 = l2 or l1
  local function add(t)
    if t and vim.trim(t) ~= '' and ensure_review(bufnr) then
      comments.add(bufnr, l1, l2, t)
      if not visible(bufnr) then
        notify('comment added (hidden)')
      end
    end
  end
  if text then
    return add(text)
  end
  editor.open({
    title = l1 == l2 and ('Comment L%d'):format(l1) or ('Comment L%d-%d'):format(l1, l2),
    width = M.config.comment.width,
    on_submit = add,
  })
end

local function comment_here()
  local c = comments.at(cur_buf(), vim.api.nvim_win_get_cursor(0)[1])
  if not c then
    notify('no comment under cursor', vim.log.levels.WARN)
  end
  return c
end

local function prompt_edit(c)
  editor.open({
    title = 'Edit comment',
    text = c.text,
    width = M.config.comment.width,
    on_submit = function(t)
      comments.update(c, t)
    end,
  })
end

function M.edit_comment(text)
  local c = comment_here()
  if not c then
    return
  end
  if text then
    return comments.update(c, text)
  end
  prompt_edit(c)
end

function M.delete_comment()
  local c = comment_here()
  if c then
    comments.delete(c)
  end
end

function M.list_comments()
  local items = comments.to_qflist()
  if #items == 0 then
    return notify('no comments')
  end
  vim.fn.setqflist({}, ' ', { title = 'xamine: ' .. M.review.name, items = items })
  vim.cmd('copen')
end

function M.show(on)
  if on == nil then
    on = not M.shown
  end
  M.shown = on
  redraw()
end

-- Opens a panel entry's file in a regular window and puts the cursor on it.
local function jump_to(it)
  local function usable(w)
    return w ~= 0 and vim.api.nvim_win_is_valid(w) and w ~= panel.win()
      and vim.bo[vim.api.nvim_win_get_buf(w)].buftype == ''
  end
  local target = vim.fn.win_getid(vim.fn.winnr('#'))
  if not usable(target) then
    target = nil
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if usable(w) then
        target = w
        break
      end
    end
  end
  if target then
    vim.api.nvim_set_current_win(target)
  else
    vim.cmd((M.config.panel.position == 'left' and 'botright' or 'topleft') .. ' vnew')
  end
  if vim.fn.resolve(vim.fn.expand('%:p')) ~= it.path then
    vim.cmd('edit ' .. vim.fn.fnameescape(it.path))
  end
  local bufnr = cur_buf()
  local r = rediff()
  if r and M.config.jump_enables_diff and not r.is_enabled(bufnr) then
    r.enable(bufnr)
  end
  comments.attach(bufnr)
  local last = vim.api.nvim_buf_line_count(bufnr)
  vim.api.nvim_win_set_cursor(0, { math.min(it.c.start, last), 0 })
  vim.cmd('normal! zz')
end

function M.toggle_panel()
  restore(vim.api.nvim_buf_get_name(cur_buf()))
  panel.toggle({
    jump = jump_to,
    edit = function(it)
      prompt_edit(it.c)
    end,
    header = function()
      local r = M.review
      if not r then
        return 'No active review'
      end
      return ('%s · %s%s'):format(r.name, r.ref or '?', M.shown and '' or ' (hidden)')
    end,
  })
end

-- Command -------------------------------------------------------------------

local function rest(args)
  return #args > 0 and table.concat(args, ' ') or nil
end

local subcommands = {
  new = function(args)
    if args[1] then
      M.new(args[1], args[2])
    else
      M.prompt_new()
    end
  end,
  open = function(args)
    if args[1] then
      M.open(args[1])
    else
      M.pick()
    end
  end,
  list = function() M.pick() end,
  close = function() M.close() end,
  remove = function(args) M.remove(args[1]) end,
  rename = function(args)
    if args[1] then
      return M.rename(args[1])
    end
    vim.ui.input({ prompt = 'New name: ', default = M.review and M.review.name }, function(n)
      if n and vim.trim(n) ~= '' then
        M.rename(vim.trim(n))
      end
    end)
  end,
  clear = function() M.clear() end,
  comment = function(args, o)
    if o.range > 0 then
      M.comment(o.line1, o.line2, rest(args))
    else
      M.comment(nil, nil, rest(args))
    end
  end,
  edit = function(args) M.edit_comment(rest(args)) end,
  delete = function() M.delete_comment() end,
  comments = function() M.list_comments() end,
  panel = function() M.toggle_panel() end,
  show = function() M.show(true) end,
  hide = function() M.show(false) end,
  toggle = function() M.show() end,
}

function M.command(o)
  local args = vim.deepcopy(o.fargs)
  local sub = table.remove(args, 1) or 'list'
  local fn = subcommands[sub]
  if not fn then
    return notify('unknown subcommand: ' .. sub, vim.log.levels.ERROR)
  end
  restore(vim.api.nvim_buf_get_name(cur_buf()))
  fn(args, o)
end

function M.complete(arglead, cmdline)
  local words = vim.split(cmdline, '%s+', { trimempty = false })
  local names
  if #words <= 2 then
    names = vim.tbl_keys(subcommands)
    table.sort(names)
  elseif #words == 3 and (words[2] == 'open' or words[2] == 'remove') then
    local root = root_of(vim.api.nvim_buf_get_name(cur_buf()))
    names = root and store.list(root) or {}
  else
    return {}
  end
  return vim.tbl_filter(function(n)
    return vim.startswith(n, arglead)
  end, names)
end

-- Setup ---------------------------------------------------------------------

local function highlights()
  local function link(name, to)
    vim.api.nvim_set_hl(0, name, { link = to, default = true })
  end
  link('XamineComment', vim.fn.hlexists('DiagnosticVirtualTextInfo') == 1 and 'DiagnosticVirtualTextInfo' or 'Comment')
  link('XamineCommentSign', 'DiagnosticInfo')
end

local function keymaps(km)
  if not km then
    return
  end
  local function map(modes, lhs, rhs, desc)
    if lhs then
      vim.keymap.set(modes, lhs, rhs, { desc = 'xamine: ' .. desc, silent = true })
    end
  end
  map('n', km.comment, function() M.comment() end, 'comment line')
  map('x', km.comment, ':Xamine comment<CR>', 'comment selection')
  map('n', km.edit, function() M.edit_comment() end, 'edit comment')
  map('n', km.delete, M.delete_comment, 'delete comment')
  map('n', km.panel, M.toggle_panel, 'comments panel')
  map('n', km.reviews, M.pick, 'reviews')
  map('n', km.new, M.prompt_new, 'new review')
  map('n', km.toggle, function() M.show() end, 'show/hide comments')
end

local initialized = false

function M.init()
  if initialized then
    return
  end
  initialized = true
  comments.visible = visible
  comments.on_change = function(path)
    if path then
      persist()
    end
    panel.refresh()
  end
  highlights()
  local group = vim.api.nvim_create_augroup('xamine', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
  vim.api.nvim_create_autocmd('BufReadPost', {
    group = group,
    callback = function(a)
      if is_file_buf(a.buf) then
        restore(vim.api.nvim_buf_get_name(a.buf))
        comments.attach(a.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd('BufWritePost', {
    group = group,
    callback = function(a)
      -- Comment positions follow edits; persist them with the file.
      if comments.has(a.buf) then
        persist()
      end
    end,
  })
  vim.api.nvim_create_autocmd('BufUnload', {
    group = group,
    callback = function(a)
      comments.detach(a.buf)
    end,
  })
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'RediffToggle',
    callback = function(a)
      if M.config.follow_diff and a.data and vim.api.nvim_buf_is_valid(a.data.buf) then
        if visible(a.data.buf) then
          comments.attach(a.data.buf)
        else
          comments.hide(a.data.buf)
        end
      end
    end,
  })
end

function M.setup(opts)
  opts = opts or {}
  if opts.keymaps == false then
    M.config.keymaps = false
    opts.keymaps = nil
  end
  M.config = vim.tbl_deep_extend('force', M.config, opts)
  store.configure(M.config.dir)
  comments.configure(M.config.comment)
  panel.configure(M.config.panel)
  M.init()
  keymaps(M.config.keymaps)
  if vim.v.vim_did_enter == 1 then
    restore(vim.api.nvim_buf_get_name(cur_buf()))
  end
end

return M
