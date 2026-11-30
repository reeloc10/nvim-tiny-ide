-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {
  config = {
    enabled = true,
    diff_command = "GitSignsDiff",
    base_ref = "HEAD",
  },
}

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  require("git_signs").setup(M.config)

  local diff = require("git_diff").setup(M.config)
  M.diff = diff.diff
  M.select_diff = diff.select_diff

  require("git_actions").setup(M.config, diff)
end

return M
