-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}

local common = require("common")

local client = nil
local read_buffer = ""
local write_queue = {}
local is_connecting = false
local on_event = nil

local function socket_path()
  return string.format("/dev/shm/tiny_debugger_%d.sock", vim.fn.getpid())
end

local function script_dir()
  local source = debug.getinfo(1, "S").source:sub(2)
  local resolved = vim.loop.fs_realpath(source) or vim.fn.fnamemodify(source, ":p")
  return vim.fs.normalize(vim.fn.fnamemodify(resolved, ":h"))
end

local function is_active()
  if client == nil then
    return false
  end

  local ok, closing = pcall(function()
    return client:is_closing()
  end)

  if not ok or closing then
    client = nil
    return false
  end

  return true
end

local function close()
  if client and not client:is_closing() then
    client:close()
  end
  client = nil
  write_queue = {}
  read_buffer = ""
end

local function process_read(chunk)
  if chunk then
    read_buffer = read_buffer .. chunk
  end

  while true do
    local newline = read_buffer:find("\n", 1, true)
    if not newline then
      break
    end

    local line = read_buffer:sub(1, newline - 1)
    read_buffer = read_buffer:sub(newline + 1)

    if line ~= "" then
      local ok, payload = pcall(vim.json.decode, line)
      if ok and type(payload) == "table" and on_event then
        on_event(payload)
      end
    end
  end
end

local function connect(callback)
  if is_active() then
    callback()
    return
  end

  if is_connecting then
    table.insert(write_queue, callback)
    return
  end

  is_connecting = true
  read_buffer = ""

  local pipe = vim.loop.new_pipe(false)
  client = pipe

  pipe:connect(socket_path(), function(err)
    is_connecting = false

    if err then
      close()
      vim.schedule(function()
        vim.api.nvim_echo({
          {
            string.format(
              "[Debugger] Socket not ready — start target script first, nvim pid = %d",
              vim.fn.getpid()
            ),
            "WarningMsg",
          },
        }, false, {})
      end)
      return
    end

    pipe:read_start(function(read_err, chunk)
      if read_err then
        close()
        vim.schedule(function()
          vim.api.nvim_echo({
            { "[Debugger] Socket read error: " .. tostring(read_err), "ErrorMsg" },
          }, false, {})
        end)
        return
      end

      if chunk == nil then
        close()
        if on_event then
          on_event({ event = "disconnected" })
        end
        return
      end

      process_read(chunk)
    end)

    vim.schedule(function()
      callback()

      local queued = write_queue
      write_queue = {}
      for _, queued_callback in ipairs(queued) do
        queued_callback()
      end
    end)
  end)
end

function M.setup(opts)
  on_event = opts and opts.on_event
end

function M.is_active()
  return is_active()
end

function M.close()
  close()
end

function M.send(payload)
  local copy = vim.tbl_extend("force", {}, payload or {})
  copy.nvim_script_dir = script_dir()

  connect(function()
    if not is_active() then
      return
    end

    client:write(vim.json.encode(copy) .. "\n", function(err)
      if err then
        close()
        vim.schedule(function()
          vim.api.nvim_echo({
            { "[Debugger] Write error: " .. tostring(err), "ErrorMsg" },
          }, false, {})
        end)
      end
    end)
  end)
end

return M
