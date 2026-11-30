-- File: tests/lua/git_stash_smoke.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local git_stash = require("git_stash")

git_stash.setup()

assert(vim.fn.exists(":GitStashBrowser") == 2, "command was not registered")

vim.cmd("GitStashBrowser")
assert(#vim.api.nvim_tabpage_list_wins(0) >= 2, "browser split did not open")

io.stdout:write("[test]: PASS — GitStashBrowser opened\n")
