-- File: dap_transport.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local uv = vim.uv or vim.loop

local function encode_frame(payload)
  local body = vim.json.encode(payload)
  return string.format("Content-Length: %d\r\n\r\n%s", #body, body)
end

function M.new(opts)
  local self = {
    cmd = assert(opts.cmd, "cmd required"),
    args = opts.args or {},
    on_message = assert(opts.on_message, "on_message required"),
    on_log = opts.on_log or function() end,
    on_exit = opts.on_exit or function() end,
    on_timeout = opts.on_timeout or function() end,
    seq = 0,
    buf = "",
    stdin = uv.new_pipe(false),
    stdout = uv.new_pipe(false),
    stderr = uv.new_pipe(false),
    handle = nil,
    handle_closed = false,
    timer = uv.new_timer(),
    closed = false,
  }

  local function close_handle()
    if self.handle and not self.handle_closed and not self.handle:is_closing() then
      self.handle_closed = true
      self.handle:close()
    end
  end

  local function feed(chunk)
    self.buf = self.buf .. chunk
    while true do
      local header_end = self.buf:find("\r\n\r\n", 1, true)
      if not header_end then break end
      local header = self.buf:sub(1, header_end - 1)
      local len = tonumber(header:match("Content%-Length:%s*(%d+)"))
      if not len then
        self.buf = self.buf:sub(header_end + 4)
        break
      end
      local body_start = header_end + 4
      local body_end = body_start + len - 1
      if #self.buf < body_end then break end
      local raw = self.buf:sub(body_start, body_end)
      self.buf = self.buf:sub(body_end + 1)
      local ok, msg = pcall(vim.json.decode, raw)
      if ok then
        self.on_message(msg)
      else
        self.on_log("JSON decode error: " .. raw)
      end
    end
  end

  function self:send(command, args)
    if self.closed or not self.stdin or self.stdin:is_closing() then
      return nil
    end
    self.seq = self.seq + 1
    local frame = encode_frame({
      seq = self.seq,
      type = "request",
      command = command,
      arguments = args or {},
    })
    self.stdin:write(frame, function(err)
      if err then
        self.on_log("stdin write error: " .. tostring(err))
      end
    end)
    self.on_log(string.format(">>> [%d] %s", self.seq, command))
    return self.seq
  end

  function self:disarm_timeout()
    if self.timer and not self.timer:is_closing() then
      self.timer:stop()
    end
  end

  function self:is_closed()
    return self.closed == true
  end

  function self:start(timeout_ms)
    local handle, pid_or_err = uv.spawn(self.cmd, {
      args = self.args,
      stdio = { self.stdin, self.stdout, self.stderr },
    }, function(code, signal)
      close_handle()
      self.on_exit(code, signal)
    end)

    if not handle then
      self.on_log("uv.spawn failed: " .. tostring(pid_or_err))
      self:close(false)
      return false
    end
    self.handle = handle
    self.handle_closed = false

    self.stdout:read_start(function(err, data)
      if err then
        self.on_log("stdout error: " .. tostring(err))
        return
      end
      if data then feed(data) end
    end)

    self.stderr:read_start(function(err, data)
      if data then self.on_log("[stderr] " .. data) end
    end)

    if timeout_ms and timeout_ms > 0 then
      self.timer:start(timeout_ms, 0, function()
        self.on_log("TIMEOUT waiting for DAP transport")
        self:close(true)
        self.on_timeout()
      end)
    end
    return true
  end

  function self:close(force_kill)
    if self.closed then return end
    self.closed = true
    if self.timer and not self.timer:is_closing() then
      self.timer:stop()
      self.timer:close()
    end
    for _, pipe in ipairs({ self.stdin, self.stdout, self.stderr }) do
      if pipe and not pipe:is_closing() then
        pipe:close()
      end
    end
    if force_kill and self.handle and not self.handle_closed and not self.handle:is_closing() then
      self.handle:kill("sigterm")
    end
    close_handle()
  end

  return self
end

return M
