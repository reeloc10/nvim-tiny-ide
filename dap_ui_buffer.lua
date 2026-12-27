-- File: dap_ui_buffer.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

function M.new()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "dap-view"

  local function render(snap)
    local lines = {
      string.format("STATE: %s", snap.state or "unknown"),
    }
    if snap.error then
      lines[#lines + 1] = "ERROR: " .. tostring(snap.error)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "FRAMES:"
    for i, f in ipairs(snap.frames or {}) do
      local src = f.source and (f.source.path or f.source.name) or "<unknown>"
      lines[#lines + 1] = string.format("  #%d %s (%s:%d)", i - 1, f.name or "?", src, f.line or 0)
    end

    local locals = {}
    local registers = {}
    for _, v in ipairs(snap.variables or {}) do
      if v.is_registers then
        registers[#registers + 1] = v
      elseif not v.is_internal then
        locals[#locals + 1] = v
      end
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = "LOCALS:"
    for _, v in ipairs(locals) do
      lines[#lines + 1] = string.format("  %s = %s (%s)", v.name or "?", v.value or "", v.type or "")
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = "REGISTERS:"
    for _, v in ipairs(registers) do
      lines[#lines + 1] = string.format("  %s = %s", v.name or "?", v.value or "")
    end

    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then return end
      vim.bo[buf].modifiable = true
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.bo[buf].modifiable = false
    end)
  end

  local function open_split()
    vim.cmd("botright vsplit")
    vim.api.nvim_win_set_buf(0, buf)
  end

  return {
    buf = buf,
    render = render,
    open_split = open_split,
  }
end

return M
