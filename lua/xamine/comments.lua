-- Comments of the active review, anchored to line ranges. Each comment is held
-- by two extmarks (range start / range end) so it follows the text while editing.
local M = {}

M.ns = vim.api.nvim_create_namespace('xamine_comments')

-- abs path -> list of { id, path, text, start, end_, line_text, buf, smark, emark }
M.store = {}
local next_id = 1
local cfg = { width = 80, sign = '▍', prefix = '  » ' }

-- Whether comments are drawn in a buffer; set by the main module.
M.visible = function()
  return true
end

-- Called after comments change; `path` is the file whose comments changed,
-- or nil after a bulk change (import / reset).
M.on_change = function() end

function M.configure(opts)
  cfg = vim.tbl_extend('force', cfg, opts or {})
end

local function key(path)
  return vim.fn.resolve(vim.fn.fnamemodify(path, ':p'))
end

function M.buf_key(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  return name ~= '' and key(name) or nil
end

local function wrap(text, width)
  local out = {}
  for _, para in ipairs(vim.split(text, '\n', { plain = true })) do
    local line = ''
    for word in para:gmatch('%S+') do
      if line ~= '' and vim.fn.strdisplaywidth(line .. ' ' .. word) > width then
        out[#out + 1] = line
        line = word
      else
        line = line == '' and word or (line .. ' ' .. word)
      end
    end
    out[#out + 1] = line
  end
  return out
end

local function mark_row(c, id)
  return vim.api.nvim_buf_get_extmark_by_id(c.buf, M.ns, id, {})[1]
end

-- Reads positions back from extmarks into the comment record.
local function sync(c)
  if c.buf and vim.api.nvim_buf_is_valid(c.buf) and c.smark then
    local s, e = mark_row(c, c.smark), mark_row(c, c.emark)
    if s and e then
      c.start, c.end_ = s + 1, math.max(e, s) + 1
      c.line_text = vim.api.nvim_buf_get_lines(c.buf, s, s + 1, false)[1] or c.line_text
    end
  end
end

local function draw(c)
  local virt = {}
  for i, l in ipairs(wrap(c.text, cfg.width)) do
    local lead = i == 1 and cfg.prefix or (' '):rep(vim.fn.strdisplaywidth(cfg.prefix))
    virt[#virt + 1] = { { lead .. l, 'XamineComment' } }
  end
  local last = vim.api.nvim_buf_line_count(c.buf) - 1
  local s, e = math.min(c.start - 1, last), math.min(c.end_ - 1, last)
  c.smark = vim.api.nvim_buf_set_extmark(c.buf, M.ns, s, 0, {
    id = c.smark,
    sign_text = cfg.sign,
    sign_hl_group = 'XamineCommentSign',
  })
  c.emark = vim.api.nvim_buf_set_extmark(c.buf, M.ns, e, 0, {
    id = c.emark,
    virt_lines = virt,
    sign_text = s ~= e and cfg.sign or nil,
    sign_hl_group = 'XamineCommentSign',
  })
end

local function undraw(c)
  if c.buf and vim.api.nvim_buf_is_valid(c.buf) then
    for _, id in ipairs({ c.smark, c.emark }) do
      pcall(vim.api.nvim_buf_del_extmark, c.buf, M.ns, id)
    end
  end
  c.smark, c.emark, c.buf = nil, nil, nil
end

-- If the file changed since the comment was made, move it to the closest
-- line that still has the anchored text.
local function reanchor(c, lines)
  if not c.line_text or lines[c.start] == c.line_text then
    return
  end
  for d = 1, #lines do
    for _, l in ipairs({ c.start - d, c.start + d }) do
      if lines[l] == c.line_text then
        local delta = l - c.start
        c.start, c.end_ = c.start + delta, c.end_ + delta
        return
      end
    end
  end
end

-- Draws all stored comments for a loaded buffer (if visible there).
function M.attach(bufnr)
  local k = M.buf_key(bufnr)
  if not k or not M.store[k] or not M.visible(bufnr) then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for _, c in ipairs(M.store[k]) do
    if c.buf ~= bufnr then
      undraw(c)
      c.buf = bufnr
      reanchor(c, lines)
      draw(c)
    end
  end
end

-- Removes the drawn comments from a buffer, keeping them in the store.
function M.hide(bufnr)
  local k = M.buf_key(bufnr)
  for _, c in ipairs(k and M.store[k] or {}) do
    if c.buf == bufnr then
      sync(c)
      undraw(c)
    end
  end
end

-- Snapshots positions before a buffer goes away.
function M.detach(bufnr)
  local k = M.buf_key(bufnr)
  for _, c in ipairs(k and M.store[k] or {}) do
    if c.buf == bufnr then
      sync(c)
      c.buf, c.smark, c.emark = nil, nil, nil
    end
  end
end

function M.has(bufnr)
  local k = M.buf_key(bufnr)
  return k ~= nil and M.store[k] ~= nil and #M.store[k] > 0
end

function M.add(bufnr, l1, l2, text)
  local k = M.buf_key(bufnr)
  local c = {
    id = next_id,
    path = k,
    text = text,
    start = l1,
    end_ = l2,
    line_text = vim.api.nvim_buf_get_lines(bufnr, l1 - 1, l1, false)[1],
  }
  next_id = next_id + 1
  M.store[k] = M.store[k] or {}
  table.insert(M.store[k], c)
  if M.visible(bufnr) then
    c.buf = bufnr
    draw(c)
  end
  M.on_change(k)
  return c
end

-- Comment whose range covers `row` (1-based); the innermost one wins.
function M.at(bufnr, row)
  local k = M.buf_key(bufnr)
  local best
  for _, c in ipairs(k and M.store[k] or {}) do
    sync(c)
    if c.start <= row and row <= c.end_ and (not best or c.end_ - c.start < best.end_ - best.start) then
      best = c
    end
  end
  return best
end

function M.update(c, text)
  c.text = text
  if c.buf then
    draw(c)
  end
  M.on_change(c.path)
end

function M.delete(c)
  local list = M.store[c.path]
  undraw(c)
  for i, x in ipairs(list or {}) do
    if x == c then
      table.remove(list, i)
      break
    end
  end
  M.on_change(c.path)
end

-- All comments as { path, c }, ordered by file then line.
function M.sorted()
  local items = {}
  for path, list in pairs(M.store) do
    for _, c in ipairs(list) do
      sync(c)
      items[#items + 1] = { path = path, c = c }
    end
  end
  table.sort(items, function(a, b)
    if a.path ~= b.path then
      return a.path < b.path
    end
    return a.c.start < b.c.start
  end)
  return items
end

function M.count()
  local n = 0
  for _, list in pairs(M.store) do
    n = n + #list
  end
  return n
end

function M.to_qflist()
  return vim.tbl_map(function(it)
    local text = it.c.text:gsub('\n', ' ⏎ ')
    return { filename = it.path, lnum = it.c.start, end_lnum = it.c.end_, text = text }
  end, M.sorted())
end

-- Serializable comments, with files relative to `root`.
function M.export(root)
  root = vim.fn.resolve(root)
  local out = {}
  for _, it in ipairs(M.sorted()) do
    local c = it.c
    out[#out + 1] = {
      file = it.path:sub(1, #root + 1) == root .. '/' and it.path:sub(#root + 2) or it.path,
      start = c.start,
      ['end'] = c.end_,
      text = c.text,
      line_text = c.line_text,
    }
  end
  return out
end

-- Drops every comment.
function M.reset()
  for _, list in pairs(M.store) do
    for _, c in ipairs(list) do
      undraw(c)
    end
  end
  M.store = {}
  M.on_change(nil)
end

-- Replaces all comments with `entries` (as produced by export).
function M.import(root, entries)
  M.reset()
  root = vim.fn.resolve(root)
  for _, e in ipairs(entries or {}) do
    local path = key(e.file:sub(1, 1) == '/' and e.file or (root .. '/' .. e.file))
    M.store[path] = M.store[path] or {}
    table.insert(M.store[path], {
      id = next_id,
      path = path,
      text = e.text,
      start = e.start,
      end_ = e['end'] or e.start,
      line_text = e.line_text,
    })
    next_id = next_id + 1
  end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      M.attach(b)
    end
  end
  M.on_change(nil)
end

return M
