-- File: dap_client.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local Transport = require("dap_transport")

local M = {}

local function default_is_register_scope(scope_name)
  if type(scope_name) ~= "string" then return false end
  return scope_name:lower():find("register", 1, true) ~= nil
end

local function default_is_internal_var(var)
  local hint = var and var.presentationHint
  return hint and hint.visibility == "internal"
end

local function default_build_launch(opts)
  return opts
end

function M.new(opts)
  local cfg = opts.config or {}
  local is_register_scope = cfg.is_register_scope or default_is_register_scope
  local is_internal_var = cfg.is_internal_var or default_is_internal_var
  local build_launch = cfg.build_launch or default_build_launch

  local self = {
    adapter_id = opts.adapter_id or cfg.adapter_id or "dap",
    config = cfg,
    on_snapshot = opts.on_snapshot or function() end,
    on_log = opts.on_log or function() end,
    state = "idle",
    locals_ready = false,
    disconnecting = false,
    last_exit = nil,
    error = nil,
    threads = {},
    frames = {},
    scopes = {},
    variables = {},
    pending_scopes = {},
    active_scope = nil,
    stopped_thread_id = nil,
    stop_generation = 0,
    pending_requests = {},
    launch_args = nil,
    breakpoints = nil,
    transport = nil,
  }

  local function send_request(command, args)
    local seq = self.transport:send(command, args)
    if seq then
      self.pending_requests[command] = {
        seq = seq,
        stop_generation = self.stop_generation,
      }
    end
  end

  local stop_scoped_commands = {
    threads = true,
    stackTrace = true,
    scopes = true,
    variables = true,
  }

  local function emit()
    self.on_snapshot({
      state = self.state,
      locals_ready = self.locals_ready,
      disconnecting = self.disconnecting,
      last_exit = self.last_exit,
      error = self.error,
      threads = self.threads,
      frames = self.frames,
      scopes = self.scopes,
      variables = self.variables,
    })
  end

  local function reset_stop_state()
    self.locals_ready = false
    self.threads = {}
    self.frames = {}
    self.scopes = {}
    self.variables = {}
    self.pending_scopes = {}
    self.active_scope = nil
    self.stopped_thread_id = nil
  end

  local function drain_scopes()
    local next_scope = table.remove(self.pending_scopes, 1)
    if not next_scope then
      self.active_scope = nil
      self.locals_ready = true
      self.state = "stopped"
      emit()
      return
    end
    self.active_scope = next_scope
    send_request("variables", { variablesReference = next_scope.variablesReference })
  end

  local function handle_response(msg)
    self.on_log(string.format("<<< RESPONSE [%s] success=%s", msg.command, tostring(msg.success)))
    local request = self.pending_requests[msg.command]
    if not request or msg.request_seq ~= request.seq then
      self.on_log(string.format(
        "ignored unmatched response [%s] request_seq=%s",
        tostring(msg.command),
        tostring(msg.request_seq)
      ))
      return
    end
    self.pending_requests[msg.command] = nil
    if stop_scoped_commands[msg.command] and request.stop_generation ~= self.stop_generation then
      self.on_log(string.format("ignored stale stop response [%s]", tostring(msg.command)))
      return
    end
    if not msg.success then
      self.state = "error"
      self.error = msg.message or ("DAP request failed: " .. tostring(msg.command))
      self.on_log(vim.inspect(msg))
      emit()
      return
    end

    if msg.command == "initialize" then
      send_request("launch", self.launch_args)
      send_request("setFunctionBreakpoints", { breakpoints = self.breakpoints or {} })
      send_request("configurationDone", {})
    elseif msg.command == "configurationDone" then
      if self.state == "starting" then
        self.state = "running"
      end
      self.transport:disarm_timeout()
      emit()
    elseif msg.command == "threads" then
      self.threads = (msg.body and msg.body.threads) or {}
      emit()
      local selected_thread = nil
      for _, thread in ipairs(self.threads) do
        if self.stopped_thread_id and thread.id == self.stopped_thread_id then
          selected_thread = thread
          break
        end
      end
      selected_thread = selected_thread or self.threads[1]
      if selected_thread then
        send_request("stackTrace", { threadId = selected_thread.id, startFrame = 0, levels = 8 })
      else
        self.locals_ready = true
        emit()
      end
    elseif msg.command == "stackTrace" then
      self.frames = (msg.body and msg.body.stackFrames) or {}
      emit()
      if self.frames[1] and self.frames[1].id then
        send_request("scopes", { frameId = self.frames[1].id })
      else
        self.locals_ready = true
        emit()
      end
    elseif msg.command == "scopes" then
      local list = (msg.body and msg.body.scopes) or {}
      self.scopes = list
      self.pending_scopes = {}
      self.variables = {}
      for _, sc in ipairs(list) do
        if sc.variablesReference and sc.variablesReference > 0 then
          table.insert(self.pending_scopes, sc)
        end
      end
      emit()
      drain_scopes()
    elseif msg.command == "variables" then
      local scope_name = self.active_scope and self.active_scope.name or ""
      local reg_scope = is_register_scope(scope_name)
      local vars = (msg.body and msg.body.variables) or {}
      for _, v in ipairs(vars) do
        local entry = vim.tbl_extend("keep", {}, v)
        entry.scope_name = scope_name
        entry.is_registers = reg_scope or is_register_scope(v.name)
        entry.is_internal = is_internal_var(v)
        table.insert(self.variables, entry)
      end
      emit()
      drain_scopes()
    elseif msg.command == "disconnect" then
      self.state = "disconnected"
      emit()
    end
  end

  local function handle_event(msg)
    self.on_log(string.format("<<< EVENT %s", msg.event))
    if msg.event == "stopped" then
      self.stop_generation = self.stop_generation + 1
      reset_stop_state()
      self.state = "stopped"
      self.stopped_thread_id = msg.body and msg.body.threadId
      emit()
      send_request("threads", {})
    elseif msg.event == "terminated" or msg.event == "exited" then
      if self.state ~= "disconnected" and not self.disconnecting then
        self.state = "exited"
        emit()
      end
    end
  end

  self.transport = Transport.new({
    cmd = assert(opts.cmd or cfg.cmd, "cmd required"),
    args = opts.args or cfg.args or {},
    on_log = self.on_log,
    on_message = function(msg)
      if msg.type == "response" then
        handle_response(msg)
      elseif msg.type == "event" then
        handle_event(msg)
      end
    end,
    on_exit = function(code, signal)
      self.last_exit = { code = code, signal = signal }
      self.on_log(string.format("adapter exited: code=%d signal=%d", code, signal))
    end,
    on_timeout = function()
      self.state = "error"
      self.error = "Timed out waiting for DAP initialization"
      emit()
    end,
  })

  function self:start(session_opts, timeout_ms)
    local raw_launch = assert(session_opts.launch, "launch args required")
    self.launch_args = build_launch(raw_launch)
    self.breakpoints = session_opts.breakpoints or { { name = "main" } }
    reset_stop_state()
    self.stop_generation = 0
    self.pending_requests = {}
    self.disconnecting = false
    self.last_exit = nil
    self.error = nil
    self.state = "starting"
    emit()

    if not self.transport:start(timeout_ms) then
      self.state = "error"
      self.error = "Failed to start DAP adapter; see session logs"
      emit()
      return
    end
    send_request("initialize", {
      clientID = "dap-client",
      adapterID = self.adapter_id,
      pathFormat = "path",
      linesStartAt1 = true,
      columnsStartAt1 = true,
    })
  end

  function self:disarm_timeout()
    self.transport:disarm_timeout()
  end

  function self:is_disconnected()
    return self.state == "disconnected"
      or self.last_exit ~= nil
      or (self.transport ~= nil and self.transport:is_closed())
  end

  function self:disconnect(terminate)
    if not self.transport or self.transport:is_closed() then
      self.on_log("disconnect skipped: transport closed or uninitialized")
      return false
    end

    self.disconnecting = true
    local seq = self.transport:send("disconnect", { terminateDebuggee = terminate ~= false })
    if seq then
      self.pending_requests.disconnect = {
        seq = seq,
        stop_generation = self.stop_generation,
      }
    else
      self.disconnecting = false
      self.on_log("disconnect skipped: stdin unavailable")
      return false
    end
    return true
  end

  function self:stop(force_kill)
    self.transport:close(force_kill)
  end

  return self
end

return M
