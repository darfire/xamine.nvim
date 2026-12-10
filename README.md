# xamine.nvim

Code review comments for Neovim (0.10+). Comments belong to named **reviews**;
you can keep several reviews per repository and switch between them.

Works on its own. With [rediff.nvim](../rediff.nvim) installed, a review remembers the ref
it was made against and switches the diff to it when opened.

## Install

```lua
-- lazy.nvim
{ 'you/xamine.nvim', opts = {} }
-- with rediff
{ 'you/rediff.nvim', opts = {} },
{ 'you/xamine.nvim', opts = {} },
```

## Reviews

A review is a file at `<repo>/.xamine/<name>.json` holding its comments, the
ref it reviews against, the branch and when it was created. Commit the folder
to share reviews, or add it to `.gitignore`.

- One review is **active** at a time; new comments go into it.
- Adding a comment with no active review starts one named after the branch.
- The active review is remembered in `.xamine/.active` and reopened in the next
  session.
- Everything is saved automatically: after each comment change and whenever
  you write a file that has comments.

## Commands

| Command | Action |
|---|---|
| `:Xamine` / `:Xamine list` | pick a review (or start a new one) |
| `:Xamine new [name] [ref]` | start a review (ref defaults to rediff's ref, else `HEAD`) |
| `:Xamine open [name]` | make a review active |
| `:Xamine close` | deactivate the review |
| `:Xamine rename [name]` | rename the active review |
| `:Xamine remove [name]` | delete a review (asks first) |
| `:Xamine clear` | delete all comments in the active review (asks first) |
| `:[range]Xamine comment [text]` | comment on the line or range |
| `:Xamine edit [text]` / `delete` | edit or delete the comment under the cursor |
| `:Xamine comments` | comments in the quickfix list |
| `:Xamine panel` | toggle the comments panel |
| `:Xamine show` / `hide` / `toggle` | show or hide comments |

### Writing comments

`comment` and `edit` without text open a floating editor under the cursor.
Comments can span several lines.

| Key | Action |
|---|---|
| `<C-s>` (normal/insert), `:w`, `<CR>` (normal) | save |
| `q` / `<Esc>` (normal), or leaving the window | cancel |

### Comments panel

Lists the active review's comments grouped by file.

| Key | Action |
|---|---|
| `<CR>` / click | jump to the comment (turns rediff on if installed) |
| `e` | edit |
| `d` | delete |
| `r` | refresh |
| `q` | close |

## Default keymaps

| Key | Action |
|---|---|
| `<leader>xc` | comment (normal: line, visual: selection) |
| `<leader>xe` / `<leader>xd` | edit / delete comment |
| `<leader>xp` | comments panel |
| `<leader>xl` | pick review |
| `<leader>xn` | new review |
| `<leader>xh` | show/hide comments |

## Configuration

```lua
require('xamine').setup({
  dir = '.xamine',
  follow_diff = false,          -- only show comments where rediff's diff is on
  set_ref_on_open = true,       -- switch rediff to the review's ref on open
  jump_enables_diff = true,     -- turn rediff on when jumping from the panel
  panel = { position = 'right', width = 50, height = 12 }, -- or 'left' / 'bottom'
  comment = { width = 80, sign = '▍', prefix = '  » ' },
  keymaps = { comment = '<leader>xc', --[[ ... ]] },
  -- keymaps = false
})
```

Highlight groups: `XamineComment`, `XamineCommentSign`.

## Tests

```sh
nvim --headless -u NONE -l tests/run.lua   # uses ../rediff.nvim (or $REDIFF) if present
```

## Not yet

- Exporting a review to Markdown
