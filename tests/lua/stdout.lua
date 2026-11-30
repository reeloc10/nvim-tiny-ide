-- File: stdout.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

-- To run:
-- env NVIM_APPNAME=nvim-dev nvim --headless -u NONE --cmd 'set rtp^=.' -c 'lua dofile("tests/lua/stdout.lua")' -c 'qa!'

print("[unit test]: PASS to stdout ?\n")

io.stdout:write("[unit test]: io.stdout to stdout\n")
