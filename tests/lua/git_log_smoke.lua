-- File: tests/lua/git_log_smoke.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local git_log = require("git_log")

git_log.setup()

assert(vim.fn.exists(":GitHistory") == 2, "command was not registered")

vim.cmd("GitHistory")

local log_buf = vim.api.nvim_get_current_buf()
assert(#vim.api.nvim_tabpage_list_wins(0) >= 2, "history split did not open")

-- git_log fetches history asynchronously, so wait for the log buffer to fill.
local loaded = vim.wait(3000, function()
  return vim.api.nvim_buf_is_valid(log_buf)
    and vim.api.nvim_buf_line_count(log_buf) > 0
end, 20)

assert(loaded, "history entries did not load within 3 seconds")

local win = vim.api.nvim_get_current_win()
local buf = vim.api.nvim_win_get_buf(win)
local row

assert(vim.wait(3000, function()
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if line:find("54f86c2", 1, true) then
      row = i
      return true
    end
  end
  return false
end), "commit 54f86c2 did not appear in the history buffer")

vim.api.nvim_win_set_cursor(win, { row, 0 })

local function run_keys(keys)
  local encoded = {}
  for _, key in ipairs(keys) do
    encoded[#encoded + 1] = vim.api.nvim_replace_termcodes(key, true, false, true)
  end

  -- "m" allows mappings; "x" executes the queued keys before returning.
  vim.api.nvim_feedkeys(table.concat(encoded), "mx", false)
end


run_keys({ "<CR>", "t" })

assert(vim.wait(3000, function()
  -- Check that the refreshed history buffer now contains the target entry.
  local buf = vim.api.nvim_get_current_buf()
  for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if line:find("54f86c2", 1, true) then return true end
  end
  return false
end), "target commit did not appear after switching history mode")

run_keys({ "<CR>"})

local function find_window_for_buffer(buf)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win)
       and vim.api.nvim_win_get_buf(win) == buf then
      return win
    end
  end
end

local history_win = find_window_for_buffer(log_buf)
assert(history_win, "history buffer is not displayed in a window")
run_keys({ "q" })

-- To get a list of all windows
-- :lua print(vim.inspect(vim.api.nvim_list_wins()))

local function list_all_windows()
  print("\n\n windows list:")
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local b = vim.api.nvim_win_get_buf(win)
    print(("win=%d buf=%d name=%s"):format(
      win, b, vim.api.nvim_buf_get_name(b)
    ))
  end
  print("\n")
end
list_all_windows()

io.stdout:write("[test]: PASS — GitHistory opened and loaded entries\n")
