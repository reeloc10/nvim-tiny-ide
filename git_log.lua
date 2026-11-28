-- File: lua/git_log.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

-- 2-window commit history diff browser with default local file history and global repo-wide toggle.

local M = {}

-- Default configuration options
M.config = {
  history_command = "GitHistory",
  max_commits = 200,
}

local common = require("common")

function M.setup(opts)
  -- Merge user configuration overrides with defaults
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  local toggle_browser, get_session = common.create_diff_browser_session({
    filetype = "git-history",
    init = function(ctx)
      -- Start in local mode by default
      local is_global = false
      local target_file = ctx.relpath

      if not target_file then
        vim.notify("File is not tracked in git repository", vim.log.levels.WARN)
        ctx.close()
        return
      end

      local commits = {}
      local line_to_commit_idx = {}

      -- Render commit headers and any expanded commit message bodies
      local function render_log(bufnr)
        line_to_commit_idx = {}
        local buf_lines = {}
        for idx, commit in ipairs(commits) do
          local prefix = commit.expanded and "[-] " or "[+] "
          local indicator = (is_global and target_file and commit.touches_target) and "★ " or "  "
          local line_str = indicator .. prefix .. commit.hash:sub(1, 7) .. " " .. commit.subject

          table.insert(buf_lines, line_str)
          line_to_commit_idx[#buf_lines] = idx

          if commit.expanded and commit.body then
            for _, body_line in ipairs(commit.body) do
              table.insert(buf_lines, "    " .. body_line)
              line_to_commit_idx[#buf_lines] = idx
            end
          end
        end

        vim.bo[bufnr].modifiable = true
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, buf_lines)
        vim.bo[bufnr].modifiable = false
      end

      -- Fetch commits asynchronously based on current mode (local vs global)
      local function fetch_commits(bufnr)
        local cmd = { "git", "log", "--format=%H %s", "-n", tostring(M.config.max_commits) }
        if not is_global and target_file then
          table.insert(cmd, "--")
          table.insert(cmd, target_file)
        end

        vim.system(cmd, { text = true }, function(res)
          if res.code ~= 0 or not res.stdout or res.stdout == "" then
            vim.schedule(function()
              vim.notify("No commit history found", vim.log.levels.WARN)
            end)
            return
          end

          commits = {}
          for line in res.stdout:gmatch("[^\r\n]+") do
            local hash, subject = line:match("^(%S+)%s+(.*)$")
            if hash then
              table.insert(commits, {
                hash = hash,
                subject = subject,
                body = nil,
                expanded = false,
                touches_target = false,
              })
            end
          end

          -- If in global mode, check git diff-tree for each commit
          if is_global and target_file then
            local pending = #commits
            for _, commit in ipairs(commits) do
              local c = commit
              vim.system({ "git", "diff-tree", "--no-commit-id", "--name-only", "-r", c.hash }, { text = true }, function(diff_res)
                if diff_res.code == 0 and diff_res.stdout then
                  c.touches_target = diff_res.stdout:find(target_file, 1, true) ~= nil
                end
                pending = pending - 1
                if pending == 0 then
                  vim.schedule(function()
                    if vim.api.nvim_buf_is_valid(bufnr) then
                      render_log(bufnr)
                    end
                  end)
                end
              end)
            end
          else
            vim.schedule(function()
              if vim.api.nvim_buf_is_valid(bufnr) then
                render_log(bufnr)
              end
            end)
          end
        end)
      end

      -- Helper to load and set diff in the session windows
      local function load_and_set_diff(commit_hash, file_path)
        local parent_res = vim.system({ "git", "show", commit_hash .. "^:" .. file_path }, { text = true }):wait()
        local target_res = vim.system({ "git", "show", commit_hash .. ":" .. file_path }, { text = true }):wait()

        local parent_content = (parent_res.code == 0 and parent_res.stdout) or ""
        local target_content = (target_res.code == 0 and target_res.stdout) or ""

        -- Temporarily turn off diff mode so window contents update cleanly without fold desyncs
        pcall(vim.cmd, "diffoff!")

        ctx.set_session_diff(
          parent_content,
          target_content,
          string.format("GitHistory://%s^/%s", commit_hash, file_path),
          string.format("GitHistory://%s/%s", commit_hash, file_path)
        )
      end

      -- Function triggered on <CR> to inspect selected commit
      local function inspect_selected_commit()
        if not vim.api.nvim_win_is_valid(ctx.log_win) then return end

        vim.api.nvim_set_current_win(ctx.log_win)

        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local commit_idx = line_to_commit_idx[cursor[1]]
        if not commit_idx then return end

        local commit = commits[commit_idx]
        local commit_hash = commit.hash

        local name_res = vim.system({ "git", "diff-tree", "--no-commit-id", "--name-only", "-r", commit_hash }, { text = true }):wait()
        if name_res.code == 0 and name_res.stdout then
          local changed_files = {}
          for file in name_res.stdout:gmatch("[^\r\n]+") do
            if file ~= "" then
              table.insert(changed_files, file)
            end
          end

          if #changed_files > 0 then
            -- Pass commit_hash explicitly into the navigator update call
            ctx.update_navigator(changed_files, commit_hash, function(c_hash, selected_file)
              load_and_set_diff(c_hash, selected_file)
            end)

            -- 2. Determine initial file to diff
            local initial_file = changed_files[1]
            if not is_global then
              for _, f in ipairs(changed_files) do
                if f == target_file then
                  initial_file = target_file
                  break
                end
              end
            end

            -- 3. Load the initial diff panes
            load_and_set_diff(commit_hash, initial_file)
          else
            vim.notify("No files changed in commit " .. commit_hash:sub(1, 7), vim.log.levels.WARN)
          end
        end
      end

      -- Function triggered on <Tab> to expand or collapse full commit message body inline
      local function toggle_commit_expansion()
        if not vim.api.nvim_win_is_valid(ctx.log_win) then return end

        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local commit_idx = line_to_commit_idx[cursor[1]]
        if not commit_idx then return end

        local commit = commits[commit_idx]

        if not commit.expanded then
          if not commit.body then
            local body_res = vim.system({ "git", "show", "-s", "--format=%B", commit.hash }, { text = true }):wait()
            if body_res.code == 0 and body_res.stdout then
              local clean_body = body_res.stdout:gsub("%s+$", "")
              commit.body = vim.split(clean_body, "\n", { plain = true })
            else
              commit.body = { "(no commit message body)" }
            end
          end
          commit.expanded = true
        else
          commit.expanded = false
        end

        render_log(ctx.log_buf)
        vim.api.nvim_win_set_cursor(ctx.log_win, { math.min(cursor[1], vim.api.nvim_buf_line_count(ctx.log_buf)), 0 })
      end

      -- Toggle between local file history and global repository history using 't'
      local function toggle_history_mode()
        is_global = not is_global
        local mode_name = is_global and "GLOBAL (Repo-wide)" or ("LOCAL (" .. target_file .. ")")
        vim.notify("Git History Mode: " .. mode_name, vim.log.levels.INFO)
        fetch_commits(ctx.log_buf)
      end

      -- Keymaps in log window
      vim.keymap.set("n", "<CR>", inspect_selected_commit, { buffer = ctx.log_buf, silent = true, desc = "Inspect commit diff" })
      vim.keymap.set("n", "<Tab>", toggle_commit_expansion, { buffer = ctx.log_buf, silent = true, desc = "Toggle commit body" })
      vim.keymap.set("n", "t", toggle_history_mode, { buffer = ctx.log_buf, silent = true, desc = "Toggle global/local history mode" })
      vim.keymap.set("n", "q", function()
        pcall(ctx.close)
      end, { buffer = ctx.log_buf, silent = true, desc = "Close history window" })

      fetch_commits(ctx.log_buf)
    end,
    on_close = function()
      -- Session closed
    end,
  })

  -- Expose user command for CLI / keymap usage
  vim.api.nvim_create_user_command(M.config.history_command, toggle_browser, {
    desc = "Open interactive commit history browser",
  })

  -- Keybinding to toggle history browser
  vim.keymap.set("n", "<leader>gh", ":" .. M.config.history_command .. "<CR>", { silent = true, desc = "Open Git commit history" })
end

return M
