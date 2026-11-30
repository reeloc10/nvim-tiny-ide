-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}
local common = require("common")

function M.relative_path(filepath)
  return common.get_repo_rel_path(filepath)
end

function M.is_tracked_in_head(filepath)
  local relpath = M.relative_path(filepath)
  if not relpath then
    return false
  end

  local result = vim.system({
    "git", "cat-file", "-e", "HEAD:" .. relpath,
  }, { text = true }):wait()

  return result.code == 0
end

function M.recent_commits(limit)
  local result = vim.system({
    "git", "log", "--format=%h %s", "-n", tostring(limit or 30),
  }, { text = true }):wait()

  local items = {}
  if result.code == 0 and result.stdout then
    for line in result.stdout:gmatch("[^\r\n]+") do
      table.insert(items, line)
    end
  end

  return items
end

return M
