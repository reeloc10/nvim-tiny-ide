-- File: lua/lua_debugger.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local uv = vim.uv
local ns = vim.api.nvim_create_namespace("init_debugger")
local pipe = nil
local dbg_win = nil

local function on_break(msg)
  local file = msg.file
  local lnum = tonumber(msg.line)
  if not file or not lnum then return end

  -- Reuse existing debug window if valid; otherwise create one split
  if not dbg_win or not vim.api.nvim_win_is_valid(dbg_win) then
    vim.cmd("split")
    dbg_win = vim.api.nvim_get_current_win()
  end

  vim.api.nvim_set_current_win(dbg_win)
  vim.cmd("edit " .. vim.fn.fnameescape(file))
  vim.api.nvim_win_set_cursor(dbg_win, { lnum, 0 })

  local bufnr = vim.api.nvim_win_get_buf(dbg_win)
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  vim.api.nvim_buf_add_highlight(bufnr, ns, "Visual", lnum - 1, 0, -1)

  print(string.format(
    "[Debug] %s:%d | Locals: %s",
    vim.fn.fnamemodify(file, ":t"),
    lnum,
    vim.inspect(msg.locals or {}, { newline = " ", indent = "" })
  ))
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

      recv_buf = recv_buf .. chunk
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
      print("[Debug] Attached to " .. sock_path .. " (<F10> step, <F5> continue)")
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
  end, { nargs = "?", complete = "file" })

  vim.keymap.set("n", opts.step_key or "<F10>", function()
    M.send_action("step")
  end, { desc = "Lua Debugger: Step" })

  vim.keymap.set("n", opts.continue_key or "<F5>", function()
    M.send_action("continue")
  end, { desc = "Lua Debugger: Continue" })
end

return M
