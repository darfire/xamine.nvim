-- Side window listing all review comments; <CR> or a click jumps to one.
local comments = require('xamine.comments')

local M = {}

local ns = vim.api.nvim_create_namespace('xamine_panel')
local cfg = { position = 'right', width = 50, height = 12 }
local state = { buf = nil, win = nil, entries = {}, handlers = {} }

function M.configure(opts)
  cfg = vim.tbl_extend('force', cfg, opts or {})
end

function M.is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

function M.win()
  return M.is_open() and state.win or nil
end

function M.refresh()
  local buf = state.buf
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local lines, entries, hls = {}, {}, {}
  local header = state.handlers.header and state.handlers.header()
  if header then
    lines[1] = header
    hls[1] = { 0, 0, -1, 'Title' }
  end
  local last
  for _, it in ipairs(comments.sorted()) do
    if it.path ~= last then
      lines[#lines + 1] = vim.fn.fnamemodify(it.path, ':~:.')
      hls[#hls + 1] = { #lines - 1, 0, -1, 'Directory' }
      last = it.path
    end
    local c = it.c
    local loc = c.start == c.end_ and tostring(c.start) or (c.start .. '-' .. c.end_)
    hls[#hls + 1] = { #lines, 2, 2 + #loc, 'LineNr' }
    for i, l in ipairs(vim.split(c.text, '\n', { plain = true })) do
      lines[#lines + 1] = ('  %-8s %s'):format(i == 1 and loc or '', l)
      entries[#lines] = it
    end
  end
  if vim.tbl_isempty(entries) then
    lines[#lines + 1] = '  No comments'
    hls[#hls + 1] = { #lines - 1, 0, -1, 'Comment' }
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(hls) do
    local end_col = h[3] == -1 and #lines[h[1] + 1] or h[3]
    vim.api.nvim_buf_set_extmark(buf, ns, h[1], h[2], { end_col = end_col, hl_group = h[4] })
  end
  state.entries = entries
end

local function entry()
  if not M.is_open() then
    return
  end
  return state.entries[vim.api.nvim_win_get_cursor(state.win)[1]]
end

local function with_entry(fn)
  return function()
    local it = entry()
    if it then
      fn(it)
    end
  end
end

local function create_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].filetype = 'xamine-panel'
  pcall(vim.api.nvim_buf_set_name, buf, 'xamine://comments')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = 'xamine: ' .. desc })
  end
  local jump = with_entry(function(it)
    state.handlers.jump(it)
  end)
  map('<CR>', jump, 'jump to comment')
  map('<LeftRelease>', jump, 'jump to comment')
  map('<2-LeftMouse>', jump, 'jump to comment')
  map('e', with_entry(function(it)
    state.handlers.edit(it)
  end), 'edit comment')
  map('d', with_entry(function(it)
    comments.delete(it.c)
  end), 'delete comment')
  map('r', M.refresh, 'refresh')
  map('q', M.close, 'close')
  vim.api.nvim_create_autocmd('BufEnter', { buffer = buf, callback = M.refresh })
  return buf
end

-- handlers: { jump = fn(entry), edit = fn(entry), header = fn() -> string? }
function M.open(handlers)
  state.handlers = handlers
  if M.is_open() then
    vim.api.nvim_set_current_win(state.win)
    return
  end
  if not (state.buf and vim.api.nvim_buf_is_valid(state.buf)) then
    state.buf = create_buf()
  end
  if cfg.position == 'bottom' then
    vim.cmd('botright ' .. cfg.height .. 'split')
  else
    vim.cmd((cfg.position == 'left' and 'topleft ' or 'botright ') .. cfg.width .. 'vsplit')
  end
  state.win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.win, state.buf)
  local wo = vim.wo[state.win]
  wo.number, wo.relativenumber, wo.signcolumn = false, false, 'no'
  wo.wrap, wo.cursorline, wo.foldcolumn = false, true, '0'
  wo.winfixwidth, wo.winfixheight = true, true
  M.refresh()
end

function M.close()
  if M.is_open() and #vim.api.nvim_list_wins() > 1 then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win = nil
end

function M.toggle(handlers)
  if M.is_open() then
    M.close()
  else
    M.open(handlers)
  end
end

return M
