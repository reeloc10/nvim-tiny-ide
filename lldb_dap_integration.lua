-- File: lldb_dap_integration.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local Config = require("lldb_dap_config")
local DapClient = require("dap_client")
local UiBuffer = require("dap_ui_buffer")

local M = {}

function M.new(opts)
  opts = opts or {}
  local ui = UiBuffer.new()
  local latest_snap = nil
  local logs = {}
  local active_client = nil
  local tearing_down = false

  local function record_log(msg)
    logs[#logs + 1] = tostring(msg)
  end

  local function teardown(force_kill, wait_ms)
    if not active_client or tearing_down then
      return
    end
    tearing_down = true

    local client = active_client
    active_client = nil

    local ok_cleanup, err_cleanup = pcall(function()
      client:disarm_timeout()

      local ok_disc, sent_or_err = pcall(function()
        return client:disconnect(true)
      end)
      if not ok_disc then
        record_log("disconnect failed: " .. tostring(sent_or_err))
        sent_or_err = false
      end

      if sent_or_err == true and (wait_ms or 0) > 0 then
        vim.wait(wait_ms, function()
          return client:is_disconnected()
        end, 25)
      end

      client:stop(force_kill == true)
    end)

    tearing_down = false

    if not ok_cleanup then
      record_log("teardown failed: " .. tostring(err_cleanup))
    end
  end

  local function start_session(session_opts, timeout_ms)
    teardown(true, 100)
    ui.open_split()

    local client
    client = DapClient.new({
      cmd = opts.cmd or Config.cmd,
      args = opts.args or Config.args,
      adapter_id = opts.adapter_id or Config.adapter_id,
      config = Config,
      on_log = record_log,
      on_snapshot = function(snap)
        if active_client ~= client then
          return
        end
        latest_snap = snap
        ui.render(snap)
        if opts.on_snapshot then
          opts.on_snapshot(snap)
        end
      end,
    })

    active_client = client
    client:start(session_opts, timeout_ms or 10000)
  end

  vim.api.nvim_create_user_command("LldbDapStart", function(cmd_opts)
    local program = cmd_opts.args ~= "" and cmd_opts.args or "/workspace/oop_demo.bin"
    start_session({
      launch = {
        program = program,
        cwd = opts.cwd or "/workspace",
        stopOnEntry = false,
      },
      breakpoints = opts.breakpoints or { { name = "main" } },
    }, opts.timeout_ms)
  end, { nargs = "?" })

  vim.api.nvim_create_user_command("LldbDapStop", function()
    teardown(true, 250)
  end, {})

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("LldbDapTeardown", { clear = true }),
    callback = function()
      teardown(true, 150)
    end,
  })

  return {
    ui = ui,
    client = function() return active_client end,
    snapshot = function() return latest_snap end,
    logs = function() return logs end,
    start = start_session,
    stop = function(force_kill, wait_ms)
      teardown(force_kill, wait_ms)
    end,
  }
end

return M
