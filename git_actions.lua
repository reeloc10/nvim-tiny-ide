-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}
local util = require("git_util")

function M.setup(_, diff)
  vim.api.nvim_create_user_command("GitResetFile", function()
    local filepath = vim.api.nvim_buf_get_name(0)
    if filepath == "" then
      return
    end

    vim.api.nvim_echo({
      { "Revert file to HEAD and reload? [y/N] (Default: Keep changes): ", "ErrorMsg" },
    }, false, {})

    local ok, input = pcall(vim.fn.input, "")
    if not ok or (input:lower() ~= "y" and input:lower() ~= "yes") then
      print("\nReset cancelled. Keeping changes.")
      return
    end

    local relpath = util.relative_path(filepath) or filepath
    local result = vim.fn.system({
      "git", "checkout", "HEAD", "--", relpath,
    })

    if vim.v.shell_error ~= 0 then
      vim.notify(
        "Failed to reset file: " .. tostring(result),
        vim.log.levels.ERROR
      )
      return
    end

    vim.cmd("edit!")
    print("\nReverted to HEAD and reloaded.")
  end, {})

  vim.api.nvim_create_user_command("GitCommitVerbose", function()
    local bufnr = vim.api.nvim_get_current_buf()

    if vim.bo[bufnr].modified then
      vim.notify(
        "Buffer has unsaved changes. Save file before committing.",
        vim.log.levels.WARN
      )
      return
    end

    local filepath = vim.api.nvim_buf_get_name(bufnr)
    if filepath == "" then
      vim.notify("Buffer has no file on disk.", vim.log.levels.WARN)
      return
    end

    local relpath = util.relative_path(filepath) or filepath
    vim.fn.system({ "git", "add", "--", relpath })

    if vim.v.shell_error ~= 0 then
      vim.api.nvim_echo({
        { "Failed to stage file with git add.", "ErrorMsg" },
      }, false, {})
      return
    end

    if util.is_tracked_in_head(filepath) then
      diff.diff(nil, true)
    else
      print("New untracked file staged for commit.")
    end

    vim.cmd("botright 15split")
    vim.cmd("terminal git commit -v")

    -- Terminal Normal mode prevents pasted or typed text from being treated
    -- as Neovim buffer edits instead of terminal process input.
    vim.bo.modifiable = false
    vim.cmd("startinsert")
  end, {})
end

return M
