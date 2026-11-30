-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local transport = require("tiny_debugger_transport")

local MAX_BREAKPOINTS = 5
local bp_ns = vim.api.nvim_create_namespace("tiny_debugger_bp")
local breakpoints = {}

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

local function clear(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, bp_ns, 0, -1)
  end
end

function M.refresh(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  clear(bufnr)

  local current_file = normalize_path(vim.api.nvim_buf_get_name(bufnr))
  local line_count = vim.api.nvim_buf_line_count(bufnr)

  for _, breakpoint in ipairs(breakpoints) do
    if normalize_path(breakpoint.file) == current_file
        and breakpoint.line >= 1
        and breakpoint.line <= line_count then
      vim.api.nvim_buf_set_extmark(bufnr, bp_ns, breakpoint.line - 1, 0, {
        sign_text = "●",
        sign_hl_group = "DiagnosticError",
        priority = 150,
      })
    end
  end
end

function M.toggle()
  local file = normalize_path(vim.api.nvim_buf_get_name(0))
  local line = vim.api.nvim_win_get_cursor(0)[1]

  for i, breakpoint in ipairs(breakpoints) do
    if normalize_path(breakpoint.file) == file and breakpoint.line == line then
      table.remove(breakpoints, i)
      echo(string.format(
        ":mb -> Breakpoint removed: %s:%d",
        vim.fn.fnamemodify(file, ":t"),
        line
      ))
      M.refresh(0)
      return
    end
  end

  if #breakpoints >= MAX_BREAKPOINTS then
    echo(
      string.format(":mb -> Maximum %d breakpoints allowed.", MAX_BREAKPOINTS),
      "WarningMsg"
    )
    return
  end

  table.insert(breakpoints, {
    file = file,
    line = line,
    hits = 0,
  })

  echo(string.format(
    ":mb -> Breakpoint %d/%d set for %s:%d",
    #breakpoints,
    MAX_BREAKPOINTS,
    vim.fn.fnamemodify(file, ":t"),
    line
  ), "MoreMsg")

  M.refresh(0)
end

function M.list()
  if #breakpoints == 0 then
    echo(":ml -> No breakpoints set.")
    return
  end

  local lines = {
    string.format("Current Breakpoints (%d/%d):", #breakpoints, MAX_BREAKPOINTS),
  }

  for i, breakpoint in ipairs(breakpoints) do
    local hits = breakpoint.hits and breakpoint.hits > 0
    local hit_text = hits
        and string.format(" [Hit: %d times]", breakpoint.hits)
        or " [Unreached]"

    table.insert(lines, string.format(
      "  [%d] %s:%d%s",
      i,
      vim.fn.fnamemodify(breakpoint.file, ":t"),
      breakpoint.line,
      hit_text
    ))
  end

  print(table.concat(lines, "\n"))
end

function M.reset(send_remote)
  breakpoints = {}

  M.refresh(0)

  if send_remote and transport.is_active() then
    transport.send({
      command = "reset_breakpoints",
      breakpoints = {},
    })
    echo(":mr -> All breakpoints reset (local and remote).")
  elseif send_remote then
    echo(":mr -> All breakpoints reset locally.")
  end
end

function M.record_hit(file, line)
  local normalized_file = normalize_path(file)

  for _, breakpoint in ipairs(breakpoints) do
    if normalize_path(breakpoint.file) == normalized_file
        and breakpoint.line == line then
      breakpoint.hits = (breakpoint.hits or 0) + 1
      return
    end
  end
end

function M.get()
  local copy = {}
  for _, breakpoint in ipairs(breakpoints) do
    table.insert(copy, {
      file = breakpoint.file,
      line = breakpoint.line,
      hits = breakpoint.hits or 0,
    })
  end
  return copy
end

function M.count()
  return #breakpoints
end

function M.clear_warning_state()
  M.refresh(0)
end

function M.setup()
  vim.api.nvim_create_autocmd("BufEnter", {
    callback = function(args)
      M.refresh(args.buf)
    end,
  })

  vim.api.nvim_create_user_command("TinyBreakpoint", function()
    M.toggle()
  end, {})

  vim.api.nvim_create_user_command("TinyListBreakpoints", function()
    M.list()
  end, {})

  vim.api.nvim_create_user_command("TinyResetBreakpoints", function()
    M.reset(true)
  end, {})

  vim.keymap.set("n", "<leader>mb", M.toggle, {
    desc = "Debugger Toggle Breakpoint",
  })
  vim.keymap.set("n", "<leader>ml", M.list, {
    desc = "Debugger List Breakpoints",
  })
  vim.keymap.set("n", "<leader>mr", function()
    M.reset(true)
  end, {
    desc = "Debugger Reset Breakpoints",
  })
end

return M
