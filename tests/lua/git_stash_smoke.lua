-- File: tests/lua/git_stash_smoke.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local helpers = dofile("tests/lua/helpers.lua")
local git_stash = require("git_stash")

git_stash.setup()

assert(vim.fn.exists(":GitStashBrowser") == 2, "command was not registered")

local file_buf = vim.api.nvim_get_current_buf()

vim.cmd("GitStashBrowser")
assert(#vim.api.nvim_tabpage_list_wins(0) >= 2, "browser split did not open")

helpers.list_all_windows()
helpers.run_keys({ "<CR>", "q" })
-- Uncomment when debugging window layout:
helpers.list_all_windows()

local file_win = helpers.find_window_for_buffer(file_buf)
assert(file_win, "original file buffer is not displayed in a window")

vim.cmd("GitStashBrowser")
assert(#vim.api.nvim_tabpage_list_wins(0) >= 2, "browser split did not open")

helpers.run_keys({ "<CR>", "<CR>", "q" })
-- Uncomment when debugging window layout:
helpers.list_all_windows()

file_win = helpers.find_window_for_buffer(file_buf)
assert(file_win, "original file buffer is not displayed in a window")

io.stdout:write("[test]: PASS — GitStashBrowser opened\n")
