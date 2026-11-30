-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local transport = require("tiny_debugger_transport")
local breakpoints = require("tiny_debugger_breakpoints")
local ui = require("tiny_debugger_ui")

local verbose_mode = false
local exec_ns = vim.api.nvim_create_namespace("tiny_debugger_exec")

local function echo(msg, highlight)
  vim.api.nvim_echo({
    { msg, highlight or "Normal" },
  }, false, {})
end

local function clear_execution_mark()
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, exec_ns, 0, -1)
  end
end

local function send(payload)
  payload.verbose = payload.verbose ~= nil and payload.verbose or verbose_mode
  transport.send(payload)
end

function M.continue_execution()
  send({
    command = "continue",
    breakpoints = breakpoints.get(),
  })
  clear_execution_mark()
  echo(string.format(
    ":mc -> Running (%d breakpoint(s)) [Verbose: %s]...",
    breakpoints.count(),
    tostring(verbose_mode)
  ), "MoreMsg")
end

function M.next_line()
  send({ command = "next" })
  clear_execution_mark()
  echo(":mn -> Next line")
end

function M.step_into()
  send({ command = "step" })
  clear_execution_mark()
  echo(":mS -> Step into")
end

function M.fetch_stack()
  send({ command = "stack" })
  echo(":ms -> Fetching call stack...")
end

function M.eval_cword()
  local cword = vim.fn.expand("<cword>")
  if cword == "" then
    echo(":mv -> No variable under cursor.", "WarningMsg")
    return
  end

  send({ command = "eval:" .. cword })
  echo(":mv -> Evaluating variable: " .. cword)
end

function M.eval_interactive()
  vim.ui.input({ prompt = "Evaluate Python expression: " }, function(input)
    if input and input ~= "" then
      send({ command = "eval:" .. input })
      echo(":mi -> Evaluating: " .. input)
    end
  end)
end

function M.toggle_verbose()
  verbose_mode = not verbose_mode
  echo(string.format(
    ":mV -> Verbose tracing %s",
    verbose_mode and "ENABLED" or "DISABLED"
  ), verbose_mode and "MoreMsg" or "Comment")
end

function M.toggle_variables()
  ui.toggle()
end

function M.quit_session()
  if not transport.is_active() then
    echo(":mq -> No active debug session found.")
    return
  end

  local choice = vim.fn.confirm(
    "Terminate active debug session?",
    "&Yes\n&No",
    2
  )

  if choice ~= 1 then
    echo(":mq -> Termination cancelled.")
    return
  end

  transport.send({ command = "quit" })
  transport.close()
  clear_execution_mark()
  echo(":mq -> Debugger session terminated.")
end

function M.on_stopped(payload)
  breakpoints.record_hit(payload.file, payload.line)

  local target_file = vim.loop.fs_realpath(payload.file)
      or vim.fn.fnamemodify(payload.file, ":p")
  target_file = vim.fs.normalize(target_file)

  local current_file = vim.loop.fs_realpath(vim.api.nvim_buf_get_name(0))
      or vim.api.nvim_buf_get_name(0)

  if vim.fs.normalize(current_file) ~= target_file then
    vim.cmd("keepalt edit " .. vim.fn.fnameescape(target_file))
  end

  local line_count = vim.api.nvim_buf_line_count(0)
  local safe_line = math.max(1, math.min(payload.line, line_count))

  vim.api.nvim_win_set_cursor(0, { safe_line, 0 })
  breakpoints.refresh(0)

  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_clear_namespace(bufnr, exec_ns, 0, -1)
  vim.api.nvim_buf_set_extmark(bufnr, exec_ns, safe_line - 1, 0, {
    line_hl_group = "Visual",
  })

  ui.update({
    locals = payload.locals,
    globals = payload.globals,
  })

  echo(string.format(
    "[Debugger] Paused at line %d (Hit count: %d)",
    payload.line,
    payload.hits or 1
  ), "MoreMsg")
end

function M.on_trace(payload)
  if verbose_mode then
    echo(string.format(
      "[Trace] %s:%d",
      vim.fn.fnamemodify(payload.file, ":t"),
      payload.line
    ), "Comment")
  end
end

function M.on_eval_result(payload)
  print(string.format("[Eval] %s = %s", payload.expr, payload.result))
end

function M.on_stack_result(payload)
  local lines = { "Call Stack (Top to Bottom):" }

  for i, frame in ipairs(payload.stack or {}) do
    table.insert(lines, string.format(
      "  [%d] %s() at %s:%d",
      i - 1,
      frame.name,
      vim.fn.fnamemodify(frame.file, ":t"),
      frame.line
    ))
  end

  print(table.concat(lines, "\n"))
end

function M.clear()
  clear_execution_mark()
end

function M.setup()
  vim.api.nvim_create_user_command("TinyContinue", function()
    M.continue_execution()
  end, {})

  vim.api.nvim_create_user_command("TinyNext", function()
    M.next_line()
  end, {})

  vim.api.nvim_create_user_command("TinyStep", function()
    M.step_into()
  end, {})

  vim.api.nvim_create_user_command("TinyStack", function()
    M.fetch_stack()
  end, {})

  vim.api.nvim_create_user_command("TinyEvalCword", function()
    M.eval_cword()
  end, {})

  vim.api.nvim_create_user_command("TinyEvalInput", function()
    M.eval_interactive()
  end, {})

  vim.api.nvim_create_user_command("TinyVerbose", function()
    M.toggle_verbose()
  end, {})

  vim.api.nvim_create_user_command("TinyVariables", function()
    M.toggle_variables()
  end, {
    desc = "Debugger Toggle Variables Sidebar",
  })

  vim.api.nvim_create_user_command("TinyQuit", function()
    M.quit_session()
  end, {})

  vim.keymap.set("n", "<leader>mc", M.continue_execution, {
    silent = true,
    desc = "Debugger Continue",
  })
  vim.keymap.set("n", "<leader>mn", M.next_line, {
    silent = true,
    desc = "Debugger Next Line",
  })
  vim.keymap.set("n", "<leader>mS", M.step_into, {
    silent = true,
    desc = "Debugger Step Into",
  })
  vim.keymap.set("n", "<leader>ms", M.fetch_stack, {
    silent = true,
    desc = "Debugger Fetch Stack",
  })
  vim.keymap.set("n", "<leader>mv", M.eval_cword, {
    silent = true,
    desc = "Debugger Eval Cword",
  })
  vim.keymap.set("n", "<leader>mi", M.eval_interactive, {
    silent = true,
    desc = "Debugger Interactive Eval",
  })
  vim.keymap.set("n", "<leader>mV", M.toggle_verbose, {
    silent = true,
    desc = "Debugger Toggle Verbose Mode",
  })
  vim.keymap.set("n", "<leader>mu", M.toggle_variables, {
    silent = true,
    desc = "Debugger Toggle Variables Sidebar",
  })
  vim.keymap.set("n", "<leader>mq", M.quit_session, {
    silent = true,
    desc = "Debugger Quit",
  })
end

return M
