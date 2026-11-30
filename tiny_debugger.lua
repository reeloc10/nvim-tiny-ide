-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local common = require("common")
local transport = require("tiny_debugger_transport")
local breakpoints = require("tiny_debugger_breakpoints")
local commands = require("tiny_debugger_commands")

local has_warned_for_buf = {}

local function normalize_path(path)
  if type(path) ~= "string" or path == "" then
    return ""
  end

  local resolved = vim.loop.fs_realpath(path) or vim.fn.fnamemodify(path, ":p")
  return vim.fs.normalize(resolved)
end

local function echo(msg, highlight)
  vim.api.nvim_echo({
    { msg, highlight or "Normal" },
  }, false, {})
end

local function show_floating_prompt(title, content, on_confirm)
  local width = math.min(70, vim.o.columns - 6)
  local height = math.min(#content + 2, vim.o.lines - 6)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, content)

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = { { " " .. title .. " ", "Title" } },
    title_pos = "center",
  })

  vim.wo[win].winhl = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.cmd("stopinsert")

  local function close()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end

  vim.keymap.set("n", "<CR>", function()
    close()
    if on_confirm then
      on_confirm()
    end
  end, { buffer = buf, silent = true })

  vim.keymap.set("n", "q", close, { buffer = buf, silent = true })
  vim.keymap.set("n", "<Esc>", close, { buffer = buf, silent = true })
end

local function has_unsaved_changes()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
      return true
    end
  end
  return false
end

local function handle_event(payload)
  if not payload or type(payload) ~= "table" then
    return
  end

  if payload.event == "stopped" then
    vim.schedule(function()
      commands.on_stopped(payload)
    end)
  elseif payload.event == "fatal_error" then
    vim.schedule(function()
      local bufnr = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_clear_namespace(
        bufnr,
        vim.api.nvim_create_namespace("tiny_debugger_exec"),
        0,
        -1
      )
      vim.api.nvim_echo({
        { "[Debugger Fatal Error] Script Location Mismatch Detected!\n", "ErrorMsg" },
        { payload.message or "", "WarningMsg" },
      }, true, {})
    end)
  elseif payload.event == "warning" then
    vim.schedule(function()
      echo("[Debugger Warning]: " .. (payload.message or ""), "WarningMsg")
    end)
  elseif payload.event == "trace" then
    vim.schedule(function()
      commands.on_trace(payload)
    end)
  elseif payload.event == "eval_result" then
    vim.schedule(function()
      commands.on_eval_result(payload)
    end)
  elseif payload.event == "stack_result" then
    vim.schedule(function()
      commands.on_stack_result(payload)
    end)
  elseif payload.event == "disconnected" then
    vim.schedule(function()
      commands.clear()
      echo("[Debugger] Program execution finished.", "Comment")
    end)
  end
end

local function setup_line_change_warning()
  vim.api.nvim_create_autocmd({
    "BufEnter",
    "TextChanged",
    "TextChangedI",
  }, {
    callback = function(args)
      local bufnr = args.buf
      local line_count = vim.api.nvim_buf_line_count(bufnr)
      local last_line_count = vim.b[bufnr].last_line_count

      if last_line_count == nil then
        vim.b[bufnr].last_line_count = line_count
        return
      end

      if line_count == last_line_count then
        return
      end

      vim.b[bufnr].last_line_count = line_count

      if breakpoints.count() == 0 then
        return
      end

      local current_file = normalize_path(vim.api.nvim_buf_get_name(bufnr))
      local breakpoint_in_file = false

      for _, breakpoint in ipairs(breakpoints.get()) do
        if normalize_path(breakpoint.file) == current_file then
          breakpoint_in_file = true
          break
        end
      end

      if breakpoint_in_file and not has_warned_for_buf[bufnr] then
        has_warned_for_buf[bufnr] = true

        vim.schedule(function()
          show_floating_prompt(
            "Breakpoint Line Mismatch Warning",
            {
              "The number of lines in this buffer has changed.",
              "Breakpoints may now point to different code.",
              "",
              "Press <Enter> to reset all breakpoints",
              "Press q or <Esc> to dismiss",
            },
            function()
              breakpoints.reset(true)
              has_warned_for_buf[bufnr] = nil
            end
          )
        end)
      end
    end,
  })
end

function M.setup()
  transport.setup({ on_event = handle_event })

  breakpoints.setup()

  -- Keep the warning cache in sync with all breakpoint resets, including
  -- resets triggered by :TinyResetBreakpoints.
  local reset_breakpoints = breakpoints.reset
  breakpoints.reset = function(...)
    has_warned_for_buf = {}
    return reset_breakpoints(...)
  end

  commands.setup()
  setup_line_change_warning()

  vim.api.nvim_create_user_command("TinyLaunch", function(opts)
    if has_unsaved_changes() then
      vim.notify(
        "Cannot launch: You have unsaved changes!",
        vim.log.levels.WARN,
        { title = "TinyLaunch" }
      )
      return
    end

    local filepath = vim.api.nvim_buf_get_name(0)
    if filepath == "" then
      print("[tiny_debugger] Error: Active buffer has no valid filename.")
      return
    end

    local code_win = vim.api.nvim_get_current_win()
    local relpath = common.get_repo_rel_path(filepath) or filepath
    local nvim_pid = vim.fn.getpid()

    local extra_args = opts.args and opts.args ~= ""
        and (" " .. opts.args)
        or ""

    local cmd = string.format(
      "python3 %s/tiny_debugger.py %d %s%s",
      common.cloned_folder,
      nvim_pid,
      relpath,
      extra_args
    )

    vim.api.nvim_echo({
      {
        string.format(
          "Execute: %s\nProceed? [y/N] (Default: Cancel): ",
          cmd
        ),
        "ErrorMsg",
      },
    }, false, {})

    local ok, input = pcall(vim.fn.input, "")
    if not ok or (input:lower() ~= "y" and input:lower() ~= "yes") then
      print("\nLaunch cancelled.")
      return
    end

    print("\nLaunching tiny_debugger...")

    if vim.api.nvim_win_is_valid(code_win) then
      vim.api.nvim_set_current_win(code_win)
    end

    vim.cmd("15split | terminal " .. cmd)
    vim.cmd("startinsert")

    vim.defer_fn(function()
      if vim.api.nvim_win_is_valid(code_win) then
        vim.api.nvim_set_current_win(code_win)
      end
      commands.continue_execution()
    end, 150)
  end, { nargs = "*" })
end

return M
