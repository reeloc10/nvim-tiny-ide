-- File: tests/lua/helpers.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

function M.run_keys(keys)
  local encoded = {}
  for _, key in ipairs(keys) do
    encoded[#encoded + 1] = vim.api.nvim_replace_termcodes(key, true, false, true)
  end

  -- "m" allows mappings; "x" executes the queued keys before returning.
  vim.api.nvim_feedkeys(table.concat(encoded), "mx", false)
end

function M.find_window_for_buffer(buf)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win)
      and vim.api.nvim_win_get_buf(win) == buf then
      return win
    end
  end
end

function M.list_all_windows()
  print("\n\n windows list:")
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    print(("win=%d buf=%d name=%s"):format(
      win, buf, vim.api.nvim_buf_get_name(buf)
    ))
  end
  print("\n")
end

return M
