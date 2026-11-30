-- File: lua/common.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

-- Single source of truth for the repository root
M.cloned_folder = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")

function M.get_repo_rel_path(filepath)
  if not filepath or filepath == "" then return nil end
  local res = vim.system({ "git", "ls-files", "--full-name", "--", filepath }, { text = true }):wait()
  if res.code ~= 0 then return nil end
  local path = vim.trim(res.stdout or "")
  return path ~= "" and path or nil
end

-- Split command output into non-empty lines.
function M.lines_from_output(stdout)
  local lines = {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    table.insert(lines, line)
  end
  return lines
end

-- Look up the item associated with the current line in a window.
function M.get_selected_item(win, line_to_item_idx, items)
  if not win or not vim.api.nvim_win_is_valid(win) then
    return nil
  end

  local row = vim.api.nvim_win_get_cursor(win)[1]
  local item_idx = line_to_item_idx[row]
  if not item_idx then
    return nil
  end

  return items[item_idx]
end

-- Reusable diff browser engine session manager supporting 3-window layouts
function M.create_diff_browser_session(opts)
  local active_session = nil

  -- Helper function to safely tear down diff windows and restore original file buffer into the surviving window
  local function close_session()
    if not active_session then return end
    pcall(vim.cmd, "diffoff!")

    local orig_win = active_session.orig_win
    local orig_bufnr = active_session.orig_bufnr

    -- 1. Jump back to the initial window and restore original file buffer
    if orig_win and vim.api.nvim_win_is_valid(orig_win) then
      vim.api.nvim_set_current_win(orig_win)
      if orig_bufnr and vim.api.nvim_buf_is_valid(orig_bufnr) then
        pcall(vim.api.nvim_win_set_buf, orig_win, orig_bufnr)
      end
    end

    -- 2. Safe window close helper excluding orig_win
    local function safe_close_win(win)
      if win and win ~= orig_win and vim.api.nvim_win_is_valid(win) then
        local tab_wins = vim.api.nvim_tabpage_list_wins(0)
        if #tab_wins > 1 then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end

    -- 3. Close all auxiliary session splits
    safe_close_win(active_session.nav_win)
    safe_close_win(active_session.right_win)
    safe_close_win(active_session.left_win)
    safe_close_win(active_session.log_win)

    active_session = nil
  end

  local function toggle_browser()
    -- Toggle off if already active
    if active_session then
      close_session()
      if opts.on_close then opts.on_close() end
      return
    end

    local orig_win = vim.api.nvim_get_current_win()
    local orig_bufnr = vim.api.nvim_get_current_buf()
    local file = vim.api.nvim_buf_get_name(orig_bufnr)
    if file == "" then
      vim.notify("Buffer has no file on disk", vim.log.levels.WARN)
      return
    end

    -- Extract repo-relative path for git execution
    local relpath = M.get_repo_rel_path(file)
    if not relpath then
      vim.notify("File is not tracked in git repository", vim.log.levels.WARN)
      return
    end

    -- Open bottom horizontal split for log selection
    vim.cmd("botright 10split")
    local log_win = vim.api.nvim_get_current_win()
    local log_buf = vim.api.nvim_create_buf(false, true)

    vim.api.nvim_win_set_buf(log_win, log_buf)
    vim.bo[log_buf].buftype = "nofile"
    vim.bo[log_buf].bufhidden = "wipe"
    vim.bo[log_buf].swapfile = false
    vim.bo[log_buf].filetype = opts.filetype or "git-history"

    -- Initialize active session state including orig_win and orig_bufnr for clean exit
    active_session = {
      orig_win = orig_win,
      orig_bufnr = orig_bufnr,
      log_win = log_win,
      nav_win = nil,
      nav_buf = nil,
      left_win = nil,
      right_win = nil,
      left_buf = nil,
      right_buf = nil,
    }

    -- Allow the module to populate buffer lines, keymaps, and callbacks
    if opts.init then
      opts.init({
        log_win = log_win,
        log_buf = log_buf,
        relpath = relpath,
        file = file,
        get_session = function() return active_session end,
        set_session_diff = function(left_content, right_content, left_name, right_name)
          M.update_diff_panes(active_session, log_win, left_content, right_content, left_name, right_name)
        end,
        update_navigator = function(file_list, commit_hash, on_select_callback)
          M.update_navigator_pane(active_session, log_win, file_list, commit_hash, on_select_callback)
        end,
        close = close_session,
      })
    end
  end

  return toggle_browser, function() return active_session end
end

-- Helper to populate or reuse the left-side changed files navigator buffer
function M.update_navigator_pane(active_session, log_win, file_list, commit_hash, on_select_callback)
  -- Check if both window and buffer are fully valid; if not, recreate them cleanly
  local nav_win_valid = active_session.nav_win and vim.api.nvim_win_is_valid(active_session.nav_win)
  local nav_buf_valid = active_session.nav_buf and vim.api.nvim_buf_is_valid(active_session.nav_buf)

  active_session._nav_files = file_list or {}
  active_session._nav_commit_hash = commit_hash

  if nav_win_valid and nav_buf_valid then
    -- Reuse existing navigator window and buffer in place
    vim.bo[active_session.nav_buf].modifiable = true
    vim.api.nvim_buf_set_lines(active_session.nav_buf, 0, -1, false, active_session._nav_files)
    vim.bo[active_session.nav_buf].readonly = true
    vim.bo[active_session.nav_buf].modifiable = false
    return
  end

  -- Clean up stale window if buffer is invalid or vice versa
  if active_session.nav_win and vim.api.nvim_win_is_valid(active_session.nav_win) then
    pcall(vim.api.nvim_win_close, active_session.nav_win, true)
  end

  -- Go to log window, move up, and create the left-most navigator split
  if vim.api.nvim_win_is_valid(log_win) then
    vim.api.nvim_set_current_win(log_win)
  end
  vim.cmd("wincmd k")
  vim.cmd("leftabove 30vsplit")

  local nav_win = vim.api.nvim_get_current_win()
  local nav_buf = vim.api.nvim_create_buf(false, true)

  vim.api.nvim_win_set_buf(nav_win, nav_buf)
  vim.bo[nav_buf].buftype = "nofile"
  vim.bo[nav_buf].bufhidden = "wipe"
  vim.bo[nav_buf].swapfile = false
  vim.bo[nav_buf].filetype = "git-changed-files"
  pcall(vim.api.nvim_buf_set_name, nav_buf, "GitChangedFiles://Navigator")

  active_session.nav_win = nav_win
  active_session.nav_buf = nav_buf

  vim.bo[nav_buf].modifiable = true
  vim.api.nvim_buf_set_lines(nav_buf, 0, -1, false, active_session._nav_files)
  vim.bo[nav_buf].readonly = true
  vim.bo[nav_buf].modifiable = false

  vim.keymap.set("n", "<CR>", function()
    if not active_session.nav_win or not vim.api.nvim_win_is_valid(active_session.nav_win) then return end
    local cursor = vim.api.nvim_win_get_cursor(active_session.nav_win)
    local row = cursor[1]

    -- Retrieve the exact text line from the buffer directly to prevent index desyncs
    local lines = vim.api.nvim_buf_get_lines(active_session.nav_buf, row - 1, row, false)
    local selected_file = vim.trim(lines[1] or "")

    if selected_file ~= "" and on_select_callback then
      on_select_callback(active_session._nav_commit_hash, selected_file)
    end
  end, { buffer = nav_buf, silent = true, desc = "Select file from changed list" })

  if vim.api.nvim_win_is_valid(log_win) then
    vim.api.nvim_set_current_win(log_win)
  end
end

-- Helper to populate or reuse upper left/right vimdiff panes and their buffers
function M.update_diff_panes(active_session, log_win, left_content, right_content, left_name, right_name)
  local l_lines = vim.split(left_content, "\n", { plain = true })
  if #l_lines > 0 and l_lines[#l_lines] == "" then table.remove(l_lines) end

  local r_lines = vim.split(right_content, "\n", { plain = true })
  if #r_lines > 0 and r_lines[#r_lines] == "" then table.remove(r_lines) end

  -- 1. If windows AND buffers are fully valid, reuse them in place!
  local left_valid = active_session.left_win and vim.api.nvim_win_is_valid(active_session.left_win) and
                     active_session.left_buf and vim.api.nvim_buf_is_valid(active_session.left_buf)
  local right_valid = active_session.right_win and vim.api.nvim_win_is_valid(active_session.right_win) and
                      active_session.right_buf and vim.api.nvim_buf_is_valid(active_session.right_buf)

  if left_valid and right_valid then
    -- Temporarily turn off diff mode so window contents update cleanly without fold desyncs
    pcall(vim.cmd, "diffoff!")

    -- Reuse & update left buffer content in place
    vim.bo[active_session.left_buf].modifiable = true
    vim.api.nvim_buf_set_lines(active_session.left_buf, 0, -1, false, l_lines)
    pcall(vim.api.nvim_buf_set_name, active_session.left_buf, left_name)
    vim.bo[active_session.left_buf].readonly = true
    vim.bo[active_session.left_buf].modifiable = false

    -- Reuse & update right buffer content in place
    vim.bo[active_session.right_buf].modifiable = true
    vim.api.nvim_buf_set_lines(active_session.right_buf, 0, -1, false, r_lines)
    pcall(vim.api.nvim_buf_set_name, active_session.right_buf, right_name)
    vim.bo[active_session.right_buf].readonly = true
    vim.bo[active_session.right_buf].modifiable = false

    -- Re-apply diff mode on the active windows
    if vim.api.nvim_win_is_valid(active_session.left_win) then
      vim.api.nvim_set_current_win(active_session.left_win)
      vim.cmd("diffthis")
    end
    if vim.api.nvim_win_is_valid(active_session.right_win) then
      vim.api.nvim_set_current_win(active_session.right_win)
      vim.cmd("diffthis")
    end

    if vim.api.nvim_win_is_valid(log_win) then
      vim.api.nvim_set_current_win(log_win)
    end
    return
  end

  -- 2. Fallback: Create buffers/windows only if they don't already exist
  local left_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(left_buf, left_name)
  vim.api.nvim_buf_set_lines(left_buf, 0, -1, false, l_lines)
  vim.bo[left_buf].readonly = true
  vim.bo[left_buf].modifiable = false
  vim.bo[left_buf].buftype = "nofile"

  -- Populate right buffer
  local right_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(right_buf, right_name)
  vim.api.nvim_buf_set_lines(right_buf, 0, -1, false, r_lines)
  vim.bo[right_buf].readonly = true
  vim.bo[right_buf].modifiable = false
  vim.bo[right_buf].buftype = "nofile"

  -- Position relative to navigator if active
  if active_session.nav_win and vim.api.nvim_win_is_valid(active_session.nav_win) then
    vim.api.nvim_set_current_win(active_session.nav_win)
    local cur = vim.api.nvim_get_current_win()
    vim.cmd("wincmd l")
    if vim.api.nvim_get_current_win() == cur then
      vim.cmd("rightbelow vsplit")
    end
  else
    if vim.api.nvim_win_is_valid(log_win) then
      vim.api.nvim_set_current_win(log_win)
    end
    vim.cmd("wincmd k")
    vim.cmd("vsplit")
  end

  local left_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(left_win, left_buf)
  vim.cmd("diffthis")

  vim.cmd("rightbelow vsplit")
  local right_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(right_win, right_buf)
  vim.cmd("diffthis")

  active_session.left_win = left_win
  active_session.right_win = right_win
  active_session.left_buf = left_buf
  active_session.right_buf = right_buf

  -- Return focus to the log window
  if vim.api.nvim_win_is_valid(log_win) then
    vim.api.nvim_set_current_win(log_win)
  end
end

return M
