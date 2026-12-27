-- File: lldb_dap_config.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {
  adapter_id = "lldb-dap",
  cmd = "/sysroot/usr/bin/lldb-dap",
  args = { "--no-lldbinit" },
}

function M.build_launch(opts)
  opts = opts or {}
  return {
    program = assert(opts.program, "program required"),
    cwd = opts.cwd or "/workspace",
    stopOnEntry = opts.stopOnEntry == true,
    args = opts.args or {},
  }
end

function M.is_register_scope(scope_name)
  if type(scope_name) ~= "string" then
    return false
  end
  return scope_name:lower():find("register", 1, true) ~= nil
end

function M.is_internal_var(var)
  local hint = var and var.presentationHint
  return hint and hint.visibility == "internal"
end

return M
