-- Floating multi-line editor for comment text.
local M = {}

local count = 0

local function trim_lines(lines)
  while #lines > 0 and vim.trim(lines[#lines]) == '' do
    table.remove(lines)
  end
  while #lines > 0 and vim.trim(lines[1]) == '' do
    table.remove(lines, 1)
  end
  return lines
end

-- opts: { title, text?, width?, on_submit = fn(text) }
-- on_submit is not called when the result is empty or the edit is cancelled.
function M.open(opts)
  count = count + 1
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'markdown'
  pcall(vim.api.nvim_buf_set_name, buf, 'xamine://comment/' .. count)
  local lines = opts.text and vim.split(opts.text, '\n', { plain = true }) or { '' }
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modified = false

  local width = math.min(math.max(opts.width or 60, 30), vim.o.columns - 4)
  local function height()
    return math.min(math.max(vim.api.nvim_buf_line_count(buf), 3), 15)
  end
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'cursor',
    row = 1,
    col = 0,
    width = width,
    height = height(),
    style = 'minimal',
    border = 'rounded',
    title = ' ' .. opts.title .. ' ',
    title_pos = 'left',
    footer = ' <C-s> save · q cancel ',
    footer_pos = 'right',
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true

  local done = false
  local function finish(submit)
    if done then
      return
    end
    done = true
    local text = table.concat(trim_lines(vim.api.nvim_buf_get_lines(buf, 0, -1, false)), '\n')
    vim.cmd('stopinsert')
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    if submit and text ~= '' then
      opts.on_submit(text)
    end
  end

  local function map(modes, lhs, fn)
    vim.keymap.set(modes, lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  map({ 'n', 'i' }, '<C-s>', function()
    finish(true)
  end)
  map('n', '<CR>', function()
    finish(true)
  end)
  map('n', 'q', function()
    finish(false)
  end)
  map('n', '<Esc>', function()
    finish(false)
  end)
  vim.api.nvim_create_autocmd('BufWriteCmd', {
    buffer = buf,
    callback = function()
      finish(true)
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    buffer = buf,
    callback = function()
      vim.schedule(function()
        finish(false)
      end)
    end,
  })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    buffer = buf,
    callback = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_set_height(win, height())
      end
    end,
  })

  vim.api.nvim_win_set_cursor(win, { #lines, #lines[#lines] })
  vim.cmd('startinsert!')
  return buf, win
end

return M
