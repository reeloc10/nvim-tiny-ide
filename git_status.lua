-- File: git_status.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local function msg(text)
  vim.schedule(function()
    vim.api.nvim_echo({ { '[git_status] ' .. tostring(text), 'None' } }, false, {})
  end)
end

-- 1. Highlight groups for Git and statusline elements
vim.api.nvim_set_hl(0, 'GitBranchClean', { fg = '#98c379', bg = '#282c34', bold = true })
vim.api.nvim_set_hl(0, 'GitBranchModified', { fg = '#e5c07b', bg = '#282c34', bold = true })
vim.api.nvim_set_hl(0, 'GitHash', { fg = '#abb2bf', bg = '#282c34' })
vim.api.nvim_set_hl(0, 'StatusMode', { fg = '#61afef', bg = '#282c34', bold = true })

vim.opt.showmode = false

-- 2. Mode translation table for clean display
local function get_current_mode()
  local modes = {
    ['n']      = 'NORMAL',
    ['no']     = 'PENDING',
    ['v']      = 'VISUAL',
    ['V']      = 'V-LINE',
    ['\x16']   = 'V-BLOCK', -- Ctrl-v
    ['s']      = 'SELECT',
    ['S']      = 'S-LINE',
    ['\x13']   = 'S-BLOCK',
    ['i']      = 'INSERT',
    ['ic']     = 'INSERT',
    ['R']      = 'REPLACE',
    ['Rv']     = 'V-REPLACE',
    ['c']      = 'COMMAND',
    ['cv']     = 'VIM EX',
    ['ce']     = 'EX',
    ['r']      = 'PROMPT',
    ['rm']     = 'MORE',
    ['r?']     = 'CONFIRM',
    ['!']      = 'SHELL',
    ['t']      = 'TERMINAL',
    ['nt']     = 'TERMINAL-NORMAL',
  }
  local current_mode = vim.api.nvim_get_mode().mode
  return modes[current_mode] or ('UNKNOWN:' .. tostring(current_mode))
end

local git_component = ''
local last_git_check = 0
local last_git_dir = nil
local not_repo_failures = 0

local function get_buffer_dir()
  local bufname = vim.api.nvim_buf_get_name(0)
  if bufname ~= '' then
    local dir = vim.fs.dirname(bufname)
    if dir and dir ~= '' and vim.fn.isdirectory(dir) == 1 then
      return dir
    end
  end
  return vim.fn.getcwd()
end

local function should_log_not_repo()
  not_repo_failures = not_repo_failures + 1
  return ((not_repo_failures - 1) % 40 == 0)
end

local function apply_statusline()
  local mode_str = '%#StatusMode# ' .. get_current_mode() .. ' %#StatusLine#'
  vim.opt.statusline = mode_str .. ' %f %r ' .. git_component .. ' %m %= %l,%c%V %P'
end

local function refresh_mode_only()
  apply_statusline()
  vim.cmd.redrawstatus()
end

local function set_git_component(component)
  git_component = component or ''
  vim.schedule(function()
    apply_statusline()
    vim.cmd.redrawstatus()
  end)
end

local function refresh_git_status(force)
  local target_dir = get_buffer_dir()
  local now = vim.uv.now()

  -- Always refresh mode/statusline immediately
  refresh_mode_only()

  if not force and target_dir == last_git_dir and (now - last_git_check) < 500 then
    return
  end

  last_git_check = now
  last_git_dir = target_dir

  vim.system({ 'git', 'branch', '--show-current' }, { text = true, cwd = target_dir }, function(branch_proc)
    if branch_proc.code ~= 0 then
      if should_log_not_repo() then
        msg(string.format(
          'git branch (%s) code=%s (#%d) err=%s',
          target_dir,
          tostring(branch_proc.code),
          not_repo_failures,
          vim.trim(branch_proc.stderr or '')
        ))
      end
      set_git_component('')
      return
    end

    not_repo_failures = 0

    local branch = (branch_proc.stdout or ''):gsub('%s+', '')

    vim.system({ 'git', 'rev-parse', '--short', 'HEAD' }, { text = true, cwd = target_dir }, function(hash_proc)
      local hash = hash_proc.code == 0 and (hash_proc.stdout or ''):gsub('%s+', '') or ''
      local label = branch ~= '' and branch or (hash ~= '' and ('HEAD@' .. hash) or '')
      if label == '' then
        set_git_component('')
        return
      end

      vim.system({ 'git', 'status', '--porcelain' }, { text = true, cwd = target_dir }, function(status_proc)
        local is_dirty = status_proc.code == 0 and (status_proc.stdout or '') ~= ''
        local branch_hl = is_dirty and 'GitBranchModified' or 'GitBranchClean'
        local suffix = is_dirty and '*' or '·'

        set_git_component(string.format(
          '%%#%s#[%s%s]%%#GitHash#[%s]%%#StatusLine#',
          branch_hl,
          label,
          suffix,
          hash
        ))
      end)
    end)
  end)
end

-- 3. Autocommands for updating statusline on events and mode changes
local grp = vim.api.nvim_create_augroup('CustomGitStatusline', { clear = true })
vim.api.nvim_create_autocmd({ 'BufEnter', 'BufWritePost', 'FocusGained' }, {
  group = grp,
  pattern = '*',
  callback = function()
    refresh_git_status(true)
  end,
})

vim.api.nvim_create_autocmd('ModeChanged', {
  group = grp,
  pattern = '*',
  callback = refresh_mode_only,
})

-- Initial trigger
refresh_git_status(true)

return M
