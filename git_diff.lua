-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}
local util = require("git_util")

function M.setup(config)
  local diff_win
  local diff_buf

  local function close_diff()
    if diff_win and vim.api.nvim_win_is_valid(diff_win) then
      vim.cmd("diffoff!")
      vim.api.nvim_win_close(diff_win, true)
    end

    if diff_buf and vim.api.nvim_buf_is_valid(diff_buf) then
      vim.api.nvim_buf_delete(diff_buf, { force = true })
    end

    diff_win = nil
    diff_buf = nil
  end

  local function diff(target_ref, force_state)
    target_ref = target_ref and target_ref ~= "" and target_ref or config.base_ref

    if diff_win and vim.api.nvim_win_is_valid(diff_win) then
      if force_state == true then
        return
      end

      if force_state == false or (force_state == nil and target_ref == config.base_ref) then
        close_diff()
        print("[tiny_debugger] Closed vimdiff split view")
        return
      end

      close_diff()
    elseif force_state == false then
      return
    end

    local filepath = vim.api.nvim_buf_get_name(0)
    if filepath == "" then
      print("[tiny_debugger] Error: Active buffer has no valid filename.")
      return
    end

    local relpath = util.relative_path(filepath)
    if not relpath then
      print("[tiny_debugger] Error: File is not tracked in git repository.")
      return
    end

    local git_object = target_ref == "STAGED" and (":" .. relpath) or (target_ref .. ":" .. relpath)

    local result = vim.system({
      "git", "show", git_object,
    }, { text = true }):wait()

    if result.code ~= 0 then
      print(string.format(
        "[tiny_debugger] Failed to fetch %s revision for vimdiff: %s",
        target_ref,
        result.stderr or ""
      ))
      return
    end

    local target_name = string.format("GitDiffRef://%s/%s", target_ref, relpath)
    for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(bufnr)
          and vim.api.nvim_buf_get_name(bufnr):match("^GitDiffRef://") then
        vim.api.nvim_buf_delete(bufnr, { force = true })
      end
    end

    diff_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(diff_buf, target_name)

    local lines = vim.split(result.stdout or "", "\n", { plain = true })
    if lines[#lines] == "" then
      table.remove(lines)
    end
    vim.api.nvim_buf_set_lines(diff_buf, 0, -1, false, lines)

    vim.bo[diff_buf].readonly = true
    vim.bo[diff_buf].modifiable = false
    vim.bo[diff_buf].buftype = "nofile"
    vim.bo[diff_buf].swapfile = false

    vim.cmd("vsplit")
    diff_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(diff_win, diff_buf)
    vim.cmd("diffthis")
    vim.cmd("wincmd p")
    vim.cmd("diffthis")

    print(string.format("[tiny_debugger] Switched to vimdiff view (Base: %s)", target_ref))
  end

  local function select_diff()
    local items = { "STAGED (Index)" }
    for _, commit in ipairs(util.recent_commits(30)) do
      table.insert(items, commit)
    end

    vim.ui.select(items, {
      prompt = "Select Base Commit for Diff:",
      format_item = function(item)
        return item
      end,
    }, function(choice)
      if not choice then
        return
      end

      local hash = choice:match("^(%S+)")
      if hash then
        diff(hash) -- Passes nil for force_state so it cleanly switches views if a diff is already open
      end
    end)
  end

  vim.api.nvim_create_user_command(config.diff_command, function(opts)
    local args = {}
    for word in (opts.args or ""):gmatch("%S+") do
      table.insert(args, word)
    end

    local target_ref = args[1]
    local force_state

    if args[2] == "true" then
      force_state = true
    elseif args[2] == "false" then
      force_state = false
    elseif args[1] == "true" then
      target_ref, force_state = nil, true
    elseif args[1] == "false" then
      target_ref, force_state = nil, false
    end

    diff(target_ref, force_state)
  end, {
    nargs = "*",
    complete = function(lead)
      local matches = {}
      if ("STAGED"):find(lead, 1, true) == 1 then
        table.insert(matches, "STAGED")
      end
      for _, commit in ipairs(util.recent_commits(30)) do
        if commit:find(lead, 1, true) == 1 then
          table.insert(matches, commit)
        end
      end
      return matches
    end,
  })

  return {
    diff = diff,
    select_diff = select_diff,
  }
end

return M
