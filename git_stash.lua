-- File: lua/git_stash.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

-- 3-window interactive git stash list & diff browser.

local M = {}

M.config = {
  stash_command = "GitStashBrowser",
}

local common = require("common")

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  local toggle_browser = common.create_diff_browser_session({
    filetype = "git-stash",
    init = function(ctx)
      -- Fetch stash entries list (%gd = reflog selector stash@{N}, %s = subject/message)
      local res = vim.system({
        "git", "stash", "list", "--format=%gd %s"
      }, { text = true }):wait()

      if res.code ~= 0 or not res.stdout then
        vim.notify("No stashes found in repository", vim.log.levels.WARN)
        ctx.close()
        return
      end

      local stashes = {}
      for line in res.stdout:gmatch("[^\r\n]+") do
        local stash_ref, message = line:match("^(stash@%{%d+%})%s+(.*)$")
        if stash_ref then
          table.insert(stashes, {
            ref = stash_ref,
            message = message,
          })
        end
      end

      local line_to_stash_idx = {}

      local function render_stash_list()
        line_to_stash_idx = {}
        local buf_lines = {}
        for idx, stash in ipairs(stashes) do
          table.insert(buf_lines, string.format("%s: %s", stash.ref, stash.message))
          line_to_stash_idx[#buf_lines] = idx
        end

        vim.bo[ctx.log_buf].modifiable = true
        vim.api.nvim_buf_set_lines(ctx.log_buf, 0, -1, false, buf_lines)
        vim.bo[ctx.log_buf].modifiable = false
      end

      render_stash_list()

      -- Helper to reload original file buffer from session state safely
      local function reload_buffer()
        local session = ctx.get_session()
        local target_buf = session and session.orig_bufnr
        if target_buf and vim.api.nvim_buf_is_valid(target_buf) then
          vim.api.nvim_buf_call(target_buf, function()
            vim.cmd.edit({ bang = true })
          end)
        end
      end

      -- Helper to refresh stash list from git
      local function refresh_stash_list()
        local list_res = vim.system({ "git", "stash", "list", "--format=%gd %s" }, { text = true }):wait()
        if list_res.code == 0 and list_res.stdout then
          stashes = {}
          for line in list_res.stdout:gmatch("[^\r\n]+") do
            local stash_ref, message = line:match("^(stash@%{%d+%})%s+(.*)$")
            if stash_ref then
              table.insert(stashes, { ref = stash_ref, message = message })
            end
          end
          render_stash_list()
        else
          stashes = {}
          render_stash_list()
        end
      end

      -- Helper to load and set diff in the session windows for a given file
      local function load_and_set_diff(stash_ref, file_path)
        local parent_res = vim.system({ "git", "show", stash_ref .. "^1:" .. file_path }, { text = true }):wait()
        local target_res = vim.system({ "git", "show", stash_ref .. ":" .. file_path }, { text = true }):wait()

        local parent_content = (parent_res.code == 0 and parent_res.stdout) or "(file not in stash parent state)"
        local target_content = (target_res.code == 0 and target_res.stdout) or "(file not present in stash)"

        local left_name = string.format("GitStash://%s^1/%s", stash_ref, file_path)
        local right_name = string.format("GitStash://%s/%s", stash_ref, file_path)

        -- Wipe any existing buffers with these names to prevent E95 collision on repeated <CR>
        for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_valid(bufnr) then
            local name = vim.api.nvim_buf_get_name(bufnr)
            if name:match(vim.pesc(left_name)) or name:match(vim.pesc(right_name)) then
              pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
            end
          end
        end

        -- Temporarily turn off diff mode so window contents update cleanly
        pcall(vim.cmd, "diffoff!")

        ctx.set_session_diff(
          parent_content,
          target_content,
          left_name,
          right_name
        )
      end

      -- Dismiss upper vimdiff and navigator panes and restore original file buffer above log window
      local function close_diff_preview()
        local session = ctx.get_session()
        if not session then return end

        pcall(vim.cmd, "diffoff!")

        -- Close navigator window if valid
        if session.nav_win and vim.api.nvim_win_is_valid(session.nav_win) then
          pcall(vim.api.nvim_win_close, session.nav_win, true)
        end
        -- Close right diff window if valid
        if session.right_win and vim.api.nvim_win_is_valid(session.right_win) then
          pcall(vim.api.nvim_win_close, session.right_win, true)
        end

        -- Update the remaining left window directly back to the original file buffer
        if session.left_win and vim.api.nvim_win_is_valid(session.left_win) then
          if session.orig_bufnr and vim.api.nvim_buf_is_valid(session.orig_bufnr) then
            vim.api.nvim_win_set_buf(session.left_win, session.orig_bufnr)
          end
        end

        session.nav_win = nil
        session.nav_buf = nil
        session.right_win = nil
        session.right_buf = nil
        session.left_win = nil
        session.left_buf = nil

        if vim.api.nvim_win_is_valid(ctx.log_win) then
          vim.api.nvim_set_current_win(ctx.log_win)
        end
        vim.notify("Diff preview closed", vim.log.levels.INFO)
      end

      -- Function triggered on <CR> to inspect selected stash
      local function inspect_selected_stash()
        if not vim.api.nvim_win_is_valid(ctx.log_win) then return end

        vim.api.nvim_set_current_win(ctx.log_win)
        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local stash_idx = line_to_stash_idx[cursor[1]]
        if not stash_idx then return end

        local stash = stashes[stash_idx]
        local stash_ref = stash.ref

        -- Query changed files for this stash commit via diff-tree
        local name_res = vim.system({ "git", "diff-tree", "--no-commit-id", "--name-only", "-r", stash_ref }, { text = true }):wait()

        local changed_files = {}
        if name_res.code == 0 and name_res.stdout then
          for file in name_res.stdout:gmatch("[^\r\n]+") do
            if file ~= "" then
              table.insert(changed_files, file)
            end
          end
        end

        -- Fallback: If diff-tree returned nothing, try listing files via git stash show
        if #changed_files == 0 then
          local show_res = vim.system({ "git", "stash", "show", "--name-only", stash_ref }, { text = true }):wait()
          if show_res.code == 0 and show_res.stdout then
            for file in show_res.stdout:gmatch("[^\r\n]+") do
              if file ~= "" then
                table.insert(changed_files, file)
              end
            end
          end
        end

        if #changed_files > 0 then
          -- Populate left-side navigator buffer with changed files
          ctx.update_navigator(changed_files, stash_ref, function(s_ref, selected_file)
            load_and_set_diff(s_ref, selected_file)
          end)

          -- Determine initial file to diff (prioritize ctx.relpath if present in stash, otherwise first file)
          local initial_file = changed_files[1]
          for _, f in ipairs(changed_files) do
            if f == ctx.relpath then
              initial_file = ctx.relpath
              break
            end
          end

          -- Load initial diff panes
          load_and_set_diff(stash_ref, initial_file)
        else
          vim.notify("No files changed in stash " .. stash_ref, vim.log.levels.WARN)
        end
      end

      -- Action helpers
      local function apply_stash()
        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local stash_idx = line_to_stash_idx[cursor[1]]
        if not stash_idx then return end
        local stash = stashes[stash_idx]

        local res = vim.system({ "git", "stash", "apply", stash.ref }, { text = true }):wait()
        if res.code == 0 then
          reload_buffer()
          vim.notify("Applied " .. stash.ref, vim.log.levels.INFO)
        else
          vim.notify("Failed to apply stash: " .. (res.stderr or ""), vim.log.levels.ERROR)
        end
      end

      local function pop_stash()
        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local stash_idx = line_to_stash_idx[cursor[1]]
        if not stash_idx then return end
        local stash = stashes[stash_idx]

        local confirm = vim.fn.confirm("Pop " .. stash.ref .. " (" .. stash.message .. ")?", "&Yes\n&No", 2)
        if confirm ~= 1 then return end

        local res = vim.system({ "git", "stash", "pop", stash.ref }, { text = true }):wait()
        if res.code == 0 then
          reload_buffer()
          vim.notify("Popped " .. stash.ref, vim.log.levels.INFO)
          refresh_stash_list()
        else
          vim.notify("Failed to pop stash: " .. (res.stderr or ""), vim.log.levels.ERROR)
        end
      end

      local function drop_stash()
        local cursor = vim.api.nvim_win_get_cursor(ctx.log_win)
        local stash_idx = line_to_stash_idx[cursor[1]]
        if not stash_idx then return end
        local stash = stashes[stash_idx]

        local confirm = vim.fn.confirm("Permanently drop " .. stash.ref .. " (" .. stash.message .. ")?", "&Yes\n&No", 2)
        if confirm ~= 1 then return end

        local res = vim.system({ "git", "stash", "drop", stash.ref }, { text = true }):wait()
        if res.code == 0 then
          vim.notify("Dropped " .. stash.ref, vim.log.levels.INFO)
          refresh_stash_list()
        else
          vim.notify("Failed to drop stash: " .. (res.stderr or ""), vim.log.levels.ERROR)
        end
      end

      -- Store current changes into a new stash with user-editable message, reload buffer to HEAD, and refresh list
      local function store_stash()
        local session = ctx.get_session()
        local target_buf = session and session.orig_bufnr

        -- Warn if original file buffer has unsaved changes on disk
        if target_buf and vim.api.nvim_buf_is_valid(target_buf) and vim.bo[target_buf].modified then
          local confirm = vim.fn.confirm("Buffer has unsaved changes on disk. Stash anyway?", "&Yes\n&No", 2)
          if confirm ~= 1 then return end
        end

        local default_msg = string.format("WIP on %s via GitStashBrowser", ctx.relpath)
        local stash_msg = vim.fn.input("Stash message: ", default_msg)
        if stash_msg == "" then
          vim.notify("Stash aborted", vim.log.levels.INFO)
          return
        end

        local res = vim.system({ "git", "stash", "push", "-m", stash_msg, "--", ctx.relpath }, { text = true }):wait()
        if res.code ~= 0 then
          vim.notify("Failed to stash changes: " .. (res.stderr or ""), vim.log.levels.ERROR)
          return
        end

        reload_buffer()
        vim.notify("Stashed changes and restored HEAD for " .. ctx.relpath, vim.log.levels.INFO)
        refresh_stash_list()
      end

      -- Keymaps in log window
      vim.keymap.set("n", "<CR>", inspect_selected_stash, { buffer = ctx.log_buf, silent = true, desc = "Inspect stash diff" })
      vim.keymap.set("n", "<Esc>", close_diff_preview, { buffer = ctx.log_buf, silent = true, desc = "Close diff preview panes" })
      vim.keymap.set("n", "a", apply_stash, { buffer = ctx.log_buf, silent = true, desc = "Apply stash" })
      vim.keymap.set("n", "p", pop_stash, { buffer = ctx.log_buf, silent = true, desc = "Pop stash" })
      vim.keymap.set("n", "d", drop_stash, { buffer = ctx.log_buf, silent = true, desc = "Drop stash" })
      vim.keymap.set("n", "s", store_stash, { buffer = ctx.log_buf, silent = true, desc = "Store (stash) current changes & reset to HEAD" })
      vim.keymap.set("n", "q", function()
        pcall(ctx.close)
        vim.notify("Git stash browser closed", vim.log.levels.INFO)
      end, { buffer = ctx.log_buf, silent = true, desc = "Close stash window" })
    end,
  })

  vim.api.nvim_create_user_command(M.config.stash_command, toggle_browser, {
    desc = "Open interactive 3-window git stash browser",
  })

  vim.keymap.set("n", "<leader>gS", ":" .. M.config.stash_command .. "<CR>", { silent = true, desc = "Open Git stash browser" })
end

return M
