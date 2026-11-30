-- File: tests/lua/git_log_smoke.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local helpers = dofile("tests/lua/helpers.lua")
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

local row
assert(vim.wait(3000, function()
  for i, line in ipairs(vim.api.nvim_buf_get_lines(log_buf, 0, -1, false)) do
    if line:find("54f86c2", 1, true) then
      row = i
      return true
    end
  end
  return false
end), "commit 54f86c2 did not appear in the history buffer")

local log_win = helpers.find_window_for_buffer(log_buf)
assert(log_win, "history buffer is not displayed in a window")
vim.api.nvim_win_set_cursor(log_win, { row, 0 })

helpers.run_keys({ "<CR>", "t" })

assert(vim.wait(3000, function()
  for _, line in ipairs(vim.api.nvim_buf_get_lines(log_buf, 0, -1, false)) do
    if line:find("54f86c2", 1, true) then return true end
  end
  return false
end), "target commit did not appear after switching history mode")

helpers.run_keys({ "<CR>" })

log_win = helpers.find_window_for_buffer(log_buf)
assert(log_win, "history buffer is not displayed in a window")
helpers.run_keys({ "q" })

-- Uncomment when debugging window layout:
-- helpers.list_all_windows()

io.stdout:write("\n[test]: PASS — GitHistory opened and loaded entries\n")
