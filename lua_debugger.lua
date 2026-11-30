-- File: lua/lua_debugger.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local uv = vim.uv
local ns = vim.api.nvim_create_namespace("init_debugger")
local bp_ns_id = vim.api.nvim_create_namespace("init_debugger_bp")
local pipe = nil
local code_win = nil
local locals_buf = nil
local locals_win = nil
local last_locals = {}
local last_globals = {}
local show_functions = false
local show_globals = false
local breakpoints = {} -- array of { file = ..., line = ... }

local function normalize_path(path)
  local resolved = vim.loop.fs_realpath(path) or vim.fn.fnamemodify(path, ":p")
  return vim.fs.normalize(resolved)
end

local function refresh_bp_signs()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      vim.api.nvim_buf_clear_namespace(bufnr, bp_ns_id, 0, -1)
      local cur_file = normalize_path(vim.api.nvim_buf_get_name(bufnr))
      local line_count = vim.api.nvim_buf_line_count(bufnr)

      for _, bp in ipairs(breakpoints) do
        if normalize_path(bp.file) == cur_file and bp.line >= 1 and bp.line <= line_count then
          vim.api.nvim_buf_set_extmark(bufnr, bp_ns_id, bp.line - 1, 0, {
            sign_text = "●",
            sign_hl_group = "DiagnosticError",
            priority = 150,
          })
        end
      end
    end
  end
end

local function ensure_locals_sidebar()
  if not locals_buf or not vim.api.nvim_buf_is_valid(locals_buf) then
    locals_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[locals_buf].buftype = "nofile"
    vim.bo[locals_buf].bufhidden = "hide"
    vim.bo[locals_buf].swapfile = false
    vim.api.nvim_buf_set_name(locals_buf, "DebuggerLocals")

    -- Map <CR> on locals/globals sidebar to inspect table values
    vim.keymap.set("n", "<CR>", function()
      local line_num = vim.api.nvim_win_get_cursor(0)[1]
      local line_text = vim.api.nvim_buf_get_lines(locals_buf, line_num - 1, line_num, false)[1] or ""
      local var_name = line_text:match("^%s*([%w_]+)%s*=")
      if var_name then
        local val = last_locals[var_name] or last_globals[var_name]
        if val ~= nil then
          vim.notify(string.format("=== Inspect: %s ===\n%s", var_name, tostring(val)), vim.log.levels.INFO)
        end
      end
    end, { buffer = locals_buf, desc = "Inspect variable under cursor" })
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

local function update_locals_sidebar(locals, globals)
  last_locals = locals or {}
  last_globals = globals or {}
  ensure_locals_sidebar()

  local lines = { string.format("=== LOCALS [Funcs: %s] ===", show_functions and "ON" or "OFF") }
  for k, v in pairs(last_locals) do
    local str_v = tostring(v)
    local is_func_or_ud = str_v:match("^<function") or str_v:match("^<userdata") or str_v:match("^<thread")

    if show_functions or not is_func_or_ud then
      local first_line = str_v:match("([^\n]+)") or str_v
      if str_v:find("\n") then first_line = "{...}" end
      table.insert(lines, string.format("  %s = %s", k, first_line))
    end
  end

  if show_globals then
    table.insert(lines, "")
    table.insert(lines, "=== GLOBALS ===")
    for k, v in pairs(last_globals) do
      local str_v = tostring(v)
      local first_line = str_v:match("([^\n]+)") or str_v
      if str_v:find("\n") then first_line = "{...}" end
      table.insert(lines, string.format("  %s = %s", k, first_line))
    end
  else
    table.insert(lines, "")
    table.insert(lines, "=== GLOBALS (:InitDebugToggleGlobals) ===")
  end

  vim.api.nvim_buf_set_lines(locals_buf, 0, -1, false, lines)
end

local function on_break(msg)
  local file = msg.file
  local lnum = tonumber(msg.line)
  if not file or not lnum then return end

  ensure_locals_sidebar()

  -- Ensure code window is a vertical split to the right of locals sidebar
  if not code_win or not vim.api.nvim_win_is_valid(code_win) then
    vim.api.nvim_set_current_win(locals_win)
    vim.cmd("rightbelow vsplit")
    code_win = vim.api.nvim_get_current_win()
  else
    vim.api.nvim_set_current_win(code_win)
  end

  local bufnr = vim.fn.bufadd(file)
  vim.fn.bufload(bufnr)
  vim.api.nvim_set_current_buf(bufnr)

  -- Safe cursor positioning: clamp line number to buffer line count
  bufnr = vim.api.nvim_win_get_buf(code_win)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if lnum > line_count then lnum = line_count end
  if lnum < 1 then lnum = 1 end

  vim.api.nvim_win_set_cursor(code_win, { lnum, 0 })

  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  vim.api.nvim_buf_add_highlight(bufnr, ns, "Visual", lnum - 1, 0, -1)

  update_locals_sidebar(msg.locals, msg.globals)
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

    for _, bp in ipairs(breakpoints) do
      pipe:write(vim.json.encode({ action = "set_breakpoint", file = bp.file, line = bp.line }) .. "\n")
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
      print("[Debug] Attached & Breakpoints synced!")
    end)
  end)
end

function M.send_action(action, extra)
  if pipe and not pipe:is_closing() then
    local payload = { action = action }
    if extra then
      for k, v in pairs(extra) do payload[k] = v end
    end
    pipe:write(vim.json.encode(payload) .. "\n")
  else
    vim.notify("[Debug] Not attached to a debugee socket.", vim.log.levels.WARN)
  end
end

local function toggle_breakpoint()
  local file = normalize_path(vim.api.nvim_buf_get_name(0))
  local line = vim.api.nvim_win_get_cursor(0)[1]

  if file == "" then
    vim.notify("[Debug] Cannot set breakpoint on nameless buffer.", vim.log.levels.WARN)
    return
  end

  local found_idx = nil
  for i, bp in ipairs(breakpoints) do
    if normalize_path(bp.file) == file and bp.line == line then
      found_idx = i
      break
    end
  end

  if found_idx then
    table.remove(breakpoints, found_idx)
    M.send_action("remove_breakpoint", { file = file, line = line })
    vim.notify(string.format("[Debug] Removed breakpoint ● at %s:%d", vim.fn.fnamemodify(file, ":t"), line), vim.log.levels.INFO)
  else
    table.insert(breakpoints, { file = file, line = line })
    M.send_action("set_breakpoint", { file = file, line = line })
    vim.notify(string.format("[Debug] Added breakpoint ● at %s:%d", vim.fn.fnamemodify(file, ":t"), line), vim.log.levels.INFO)
  end

  refresh_bp_signs()
end

local function list_breakpoints()
  if #breakpoints == 0 then
    vim.notify("[Debug] No active breakpoints.", vim.log.levels.INFO)
    return
  end
  local lines = { string.format("Active Breakpoints (%d):", #breakpoints) }
  for i, bp in ipairs(breakpoints) do
    table.insert(lines, string.format("  ● [%d] %s:%d", i, vim.fn.fnamemodify(bp.file, ":t"), bp.line))
  end
  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end

local function clear_breakpoints()
  breakpoints = {}
  M.send_action("clear_breakpoints")
  refresh_bp_signs()
  vim.notify("[Debug] All breakpoints cleared.", vim.log.levels.INFO)
end

function M.setup(opts)
  opts = opts or {}
  local sock_path = opts.sock_path or "/dev/shm/nvim_init_dbg.sock"

  vim.api.nvim_create_autocmd("BufEnter", {
    callback = function()
      refresh_bp_signs()
    end,
  })

  vim.api.nvim_create_user_command("InitDebugAttach", function(cmd_opts)
    local target = (cmd_opts.args ~= "" and cmd_opts.args) or sock_path
    M.attach(target)
  end, { nargs = "?", complete = "file", desc = "Attach to init debugger socket" })

  vim.api.nvim_create_user_command("InitDebugBreakpoint", toggle_breakpoint, { desc = "Toggle breakpoint at cursor" })
  vim.api.nvim_create_user_command("InitDebugListBreakpoints", list_breakpoints, { desc = "List all breakpoints" })
  vim.api.nvim_create_user_command("InitDebugClearBreakpoints", clear_breakpoints, { desc = "Clear all breakpoints" })

  vim.api.nvim_create_user_command("InitDebugStep", function() M.send_action("step") end, {})
  vim.api.nvim_create_user_command("InitDebugNext", function() M.send_action("next") end, {})
  vim.api.nvim_create_user_command("InitDebugUp", function() M.send_action("up") end, {})
  vim.api.nvim_create_user_command("InitDebugContinue", function() M.send_action("continue") end, {})

  vim.api.nvim_create_user_command("InitDebugToggleFunctions", function()
    show_functions = not show_functions
    vim.notify(string.format("[Debug] Show functions in sidebar: %s", tostring(show_functions)), vim.log.levels.INFO)
    if vim.tbl_count(last_locals) > 0 then update_locals_sidebar(last_locals, last_globals) end
  end, {})

  vim.api.nvim_create_user_command("InitDebugToggleGlobals", function()
    show_globals = not show_globals
    vim.notify(string.format("[Debug] Show globals in sidebar: %s", tostring(show_globals)), vim.log.levels.INFO)
    if vim.tbl_count(last_locals) > 0 then update_locals_sidebar(last_locals, last_globals) end
  end, {})

  if opts.step_key then vim.keymap.set("n", opts.step_key, "<cmd>InitDebugStep<CR>") end
  if opts.next_key then vim.keymap.set("n", opts.next_key, "<cmd>InitDebugNext<CR>") end
  if opts.up_key then vim.keymap.set("n", opts.up_key, "<cmd>InitDebugUp<CR>") end
  if opts.continue_key then vim.keymap.set("n", opts.continue_key, "<cmd>InitDebugContinue<CR>") end
  if opts.breakpoint_key then vim.keymap.set("n", opts.breakpoint_key, "<cmd>InitDebugBreakpoint<CR>") end
end

return M
