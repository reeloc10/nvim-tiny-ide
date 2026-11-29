-- File: lua/lua_debugger.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local uv = vim.uv
local ns = vim.api.nvim_create_namespace("init_debugger")
local pipe = nil
local code_win = nil
local locals_buf = nil
local locals_win = nil

local function ensure_locals_sidebar()
  if not locals_buf or not vim.api.nvim_buf_is_valid(locals_buf) then
    locals_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[locals_buf].buftype = "nofile"
    vim.bo[locals_buf].bufhidden = "hide"
    vim.bo[locals_buf].swapfile = false
    vim.api.nvim_buf_set_name(locals_buf, "DebuggerLocals")
  end

  if not locals_win or not vim.api.nvim_win_is_valid(locals_win) then
    -- Open dedicated left split for locals sidebar
    vim.cmd("topleft vsplit")
    locals_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(locals_win, locals_buf)
    vim.api.nvim_win_set_width(locals_win, 35)
    vim.wo[locals_win].winfixwidth = true
  end
end

local function update_locals_sidebar(locals)
  ensure_locals_sidebar()
  local lines = { "=== DEBUG LOCALS ===" }
  for k, v in pairs(locals or {}) do
    table.insert(lines, string.format("  %s = %s", k, v))
  end
  vim.api.nvim_buf_set_lines(locals_buf, 0, -1, false, lines)
end

local function on_break(msg)
  local file = msg.file
  local lnum = tonumber(msg.line)
  if not file or not lnum then return end

  ensure_locals_sidebar()

  -- Find or create code editing window next to sidebar
  if not code_win or not vim.api.nvim_win_is_valid(code_win) then
    vim.api.nvim_set_current_win(locals_win)
    vim.cmd("rightbelow vsplit")
    code_win = vim.api.nvim_get_current_win()
  end

  vim.api.nvim_set_current_win(code_win)
  vim.cmd("edit " .. vim.fn.fnameescape(file))

  -- Safe cursor positioning: clamp line number to buffer line count
  local bufnr = vim.api.nvim_win_get_buf(code_win)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if lnum > line_count then
    lnum = line_count
  end
  if lnum < 1 then
    lnum = 1
  end

  vim.api.nvim_win_set_cursor(code_win, { lnum, 0 })

  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  vim.api.nvim_buf_add_highlight(bufnr, ns, "Visual", lnum - 1, 0, -1)

  update_locals_sidebar(msg.locals)
end

function M.attach(sock_path)
  sock_path = sock_path or "/dev/shm/nvim_init_dbg.sock"

  if pipe and not pipe:is_closing() then
    pipe:close()
  end

  pipe = uv.new_pipe(false)
  local recv_buf = ""

  pipe:connect(sock_path, function(err)
    if err then
      vim.schedule(function()
        vim.notify("[Debug] Connect failed: " .. tostring(err), vim.log.levels.ERROR)
      end)
      return
    end

    pipe:read_start(function(read_err, chunk)
      if read_err or not chunk then
        vim.schedule(function()
          print("[Debug] Debugee disconnected.")
        end)
        return
      end

      recv_buf = recv_buf .. chunk and recv_buf .. chunk
      while true do
        local nl = recv_buf:find("\n", 1, true)
        if not nl then break end
        local line = recv_buf:sub(1, nl - 1)
        recv_buf = recv_buf:sub(nl + 1)

        local ok, msg = pcall(vim.json.decode, line)
        if ok and msg and msg.type == "break" then
          vim.schedule(function()
            on_break(msg)
          end)
        end
      end
    end)

    vim.schedule(function()
      print("[Debug] Attached! Commands: :InitDebugStep, :InitDebugNext, :InitDebugContinue")
    end)
  end)
end

function M.send_action(action)
  if pipe and not pipe:is_closing() then
    pipe:write(vim.json.encode({ action = action }) .. "\n")
  else
    vim.notify("[Debug] Not attached to a debugee socket.", vim.log.levels.WARN)
  end
end

function M.setup(opts)
  opts = opts or {}
  local sock_path = opts.sock_path or "/dev/shm/nvim_init_dbg.sock"

  vim.api.nvim_create_user_command("InitDebugAttach", function(cmd_opts)
    local target = (cmd_opts.args ~= "" and cmd_opts.args) or sock_path
    M.attach(target)
  end, { nargs = "?", complete = "file", desc = "Attach to init debugger socket" })

  vim.api.nvim_create_user_command("InitDebugStep", function()
    M.send_action("step")
  end, { desc = "Lua Debugger: Step Into" })

  vim.api.nvim_create_user_command("InitDebugNext", function()
    M.send_action("next")
  end, { desc = "Lua Debugger: Step Over" })

  vim.api.nvim_create_user_command("InitDebugContinue", function()
    M.send_action("continue")
  end, { desc = "Lua Debugger: Continue" })

  -- Opt-in keymaps only if explicitly passed in opts
  if opts.step_key then
    vim.keymap.set("n", opts.step_key, "<cmd>InitDebugStep<CR>", { desc = "Lua Debugger: Step" })
  end

  if opts.next_key then
    vim.keymap.set("n", opts.next_key, "<cmd>InitDebugNext<CR>", { desc = "Lua Debugger: Step Over" })
  end

  if opts.continue_key then
    vim.keymap.set("n", opts.continue_key, "<cmd>InitDebugContinue<CR>", { desc = "Lua Debugger: Continue" })
  end
end

return M
