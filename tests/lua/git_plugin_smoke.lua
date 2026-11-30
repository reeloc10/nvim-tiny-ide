-- File: tests/lua/git_plugin_smoke.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local helpers = dofile("tests/lua/helpers.lua")
local git_plugin = require("git_plugin")

git_plugin.setup({ enabled = false })

local function runcommand(cmd)
  assert(vim.fn.exists(":" .. cmd) == 2, "command " .. cmd .. " was not registered")
  vim.cmd(cmd)
end

runcommand("GitSignsDiff")
helpers.list_all_windows()
runcommand("GitSignsDiff")
helpers.list_all_windows()
runcommand("GitSignsToggle")
runcommand("GitSignsInspect")

-- Automatic 'y' response
local original_input = vim.fn.input
local input_was_requested = false

vim.fn.input = function()
  input_was_requested = true
  return "y"
end

local ok, err = pcall(vim.cmd, "GitResetFile")
vim.fn.input = original_input

assert(ok, "GitResetFile failed: " .. tostring(err))
assert(input_was_requested, "GitResetFile did not request confirmation")

runcommand("GitSignsDiff")
runcommand("GitSignsDiff")

io.stdout:write("[test]: git_plugin PASS\n")
