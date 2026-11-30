-- File: hello_world.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

-- To run:
-- env NVIM_APPNAME=nvim-dev nvim --headless -u NONE --cmd 'set rtp^=.' -c 'lua dofile("tests/lua/hello_world.lua")' -c 'qa!'

print("[unit test]: Before stderr\n")

vim.notify("stderr test: vim.log.levels.ERROR\n", vim.log.levels.ERROR)
io.stderr:write("stderr test: io.stderr\n")

print("[unit test]: Hello world.\n")
