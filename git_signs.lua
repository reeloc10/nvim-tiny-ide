-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}
local util = require("git_util")

local ns_col1 = vim.api.nvim_create_namespace("native_git_signs_col1")
local ns_col2 = vim.api.nvim_create_namespace("native_git_signs_col2")
local hunk_cache = {}

local function clear_buffer(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  vim.api.nvim_buf_clear_namespace(bufnr, ns_col1, 0, -1)
  vim.api.nvim_buf_clear_namespace(bufnr, ns_col2, 0, -1)
  hunk_cache[bufnr] = nil
end

local function get_words(text)
  local words = {}
  for start_pos, word in text:gmatch("()(%S+)") do
    table.insert(words, {
      text = word,
      start = start_pos - 1,
      finish = start_pos - 1 + #word,
    })
  end
  return words
end

local function highlight_groups()
  vim.api.nvim_set_hl(0, "GitSignsAdd", {
    fg = "#2ecc71", default = true,
  })
  vim.api.nvim_set_hl(0, "GitSignsDelete", {
    fg = "#e74c3c", default = true,
  })
  vim.api.nvim_set_hl(0, "GitSignsChange", {
    fg = "#f1c40f", default = true,
  })
  vim.api.nvim_set_hl(0, "GitSignsWordChange", {
    fg = "#f1c40f", underline = true, default = true,
  })
end

local function render_hunk(bufnr, old_lines, line_signs, start_a, count_a, start_b, count_b)
  local line_count = vim.api.nvim_buf_line_count(bufnr)

  if count_a == 0 and count_b > 0 then
    for i = 0, count_b - 1 do
      local target = start_b - 1 + i
      if target >= 0 and target < line_count then
        line_signs[target] = { col1 = "+", col2 = "" }
      end
    end
    return
  end

  if count_a > 0 and count_b == 0 then
    local target = math.min(line_count - 1, math.max(0, start_b - 1))
    line_signs[target] = line_signs[target] or { col1 = "", col2 = "" }

    local existing = tonumber(line_signs[target].col2) or 0
    line_signs[target].col2 = tostring(math.min(9, existing + count_a))
    return
  end

  for i = 0, count_b - 1 do
    local target = start_b - 1 + i
    if target >= 0 and target < line_count then
      line_signs[target] = { col1 = "~", col2 = "" }

      local old_index = start_a + math.min(i, count_a - 1)
      local old_words = get_words(old_lines[old_index] or "")
      local current = vim.api.nvim_buf_get_lines(bufnr, target, target + 1, false)[1] or ""
      local new_words = get_words(current)

      for _, new_word in ipairs(new_words) do
        local found = false
        for _, old_word in ipairs(old_words) do
          if new_word.text == old_word.text then
            found = true
            break
          end
        end

        if not found and new_word.start < #current then
          vim.api.nvim_buf_set_extmark(bufnr, ns_col1, target, new_word.start, {
            end_col = math.min(new_word.finish, #current),
            hl_group = "GitSignsWordChange",
            priority = 50,
          })
        end
      end
    end
  end

  if count_a > count_b then
    local target = math.min(
      line_count - 1,
      math.max(0, start_b - 1 + count_b - 1)
    )
    line_signs[target] = line_signs[target] or { col1 = "~", col2 = "" }

    local existing = tonumber(line_signs[target].col2) or 0
    line_signs[target].col2 = tostring(math.min(9, existing + count_a - count_b))
  end
end

local function update(config)
  if not config.enabled then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local filepath = vim.api.nvim_buf_get_name(bufnr)
  if filepath == "" or filepath:match("^GitDiffRef://") then
    return
  end

  if vim.bo[bufnr].buftype ~= "" then
    return
  end

  vim.opt_local.signcolumn = "yes:2"
  clear_buffer(bufnr)

  local relpath = util.relative_path(filepath)
  if not relpath then
    return
  end

  vim.system({ "git", "show", "HEAD:" .. relpath, "--" }, { text = true }, function(result)
    if result.code ~= 0 or not result.stdout then
      return
    end

    vim.schedule(function()
      if not config.enabled or not vim.api.nvim_buf_is_valid(bufnr) then
        return
      end

      clear_buffer(bufnr)

      local current_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      local line_count = #current_lines
      if line_count == 0 then
        return
      end

      local new_text = table.concat(current_lines, "\n") .. "\n"
      local hunks = vim.diff(result.stdout, new_text, {
        result_type = "indices",
        algorithm = "histogram",
      })

      if not hunks then
        return
      end

      local old_lines = vim.split(result.stdout, "\n", { plain = true })
      if old_lines[#old_lines] == "" then
        table.remove(old_lines)
      end

      local line_signs = {}
      local detected_hunks = {}

      for _, hunk in ipairs(hunks) do
        local start_a, count_a, start_b, count_b =
          hunk[1], hunk[2], hunk[3], hunk[4]

        local hunk_line = math.max(1, start_b)
        if hunk_line <= line_count then
          table.insert(detected_hunks, hunk_line)
        end

        render_hunk(
          bufnr,
          old_lines,
          line_signs,
          start_a,
          count_a,
          start_b,
          count_b
        )
      end

      table.sort(detected_hunks)
      local unique_hunks = {}
      for _, line in ipairs(detected_hunks) do
        if unique_hunks[#unique_hunks] ~= line then
          table.insert(unique_hunks, line)
        end
      end
      hunk_cache[bufnr] = unique_hunks

      for line = 0, line_count - 1 do
        local sign = line_signs[line]
        if sign then
          if sign.col1 ~= "" then
            vim.api.nvim_buf_set_extmark(bufnr, ns_col1, line, 0, {
              sign_text = sign.col1,
              sign_hl_group = sign.col1 == "~" and "GitSignsChange" or "GitSignsAdd",
              priority = 50,
            })
          end

          if sign.col2 ~= "" then
            vim.api.nvim_buf_set_extmark(bufnr, ns_col2, line, 0, {
              sign_text = sign.col2,
              sign_hl_group = "GitSignsDelete",
              priority = 50,
            })
          end
        end
      end
    end)
  end)
end

local function navigate(direction)
  local bufnr = vim.api.nvim_get_current_buf()
  local hunks = hunk_cache[bufnr]

  if not hunks or #hunks == 0 then
    print("[GitSigns] No changes/hunks in buffer.")
    return
  end

  local current_line = vim.api.nvim_win_get_cursor(0)[1]
  local target

  if direction == "next" then
    for _, line in ipairs(hunks) do
      if line > current_line then
        target = line
        break
      end
    end
    target = target or hunks[1]
  else
    for i = #hunks, 1, -1 do
      if hunks[i] < current_line then
        target = hunks[i]
        break
      end
    end
    target = target or hunks[#hunks]
  end

  vim.api.nvim_win_set_cursor(0, { target, 0 })
  vim.cmd("normal! zz")

  for i, line in ipairs(hunks) do
    if line == target then
      print(string.format("[Hunk %d/%d] Line %d", i, #hunks, target))
      break
    end
  end
end

function M.setup(config)
  highlight_groups()

  vim.api.nvim_create_user_command("GitSignsToggle", function()
    config.enabled = not config.enabled
    print("Native Git Signs enabled: " .. tostring(config.enabled))

    if config.enabled then
      update(config)
    else
      clear_buffer(vim.api.nvim_get_current_buf())
    end
  end, {})

  vim.api.nvim_create_user_command("GitSignsInspect", function()
    update(config)
    print("GitSigns inspection requested.")
  end, {})

  vim.keymap.set("n", "]c", function()
    navigate("next")
  end, { silent = true, desc = "Next git hunk" })

  vim.keymap.set("n", "[c", function()
    navigate("previous")
  end, { silent = true, desc = "Previous git hunk" })

  vim.api.nvim_create_autocmd({
    "BufEnter", "BufWritePost", "FocusGained", "TextChanged", "TextChangedI",
  }, {
    callback = function()
      update(config)
    end,
  })
end

return M
