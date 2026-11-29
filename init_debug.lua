-- File: init_debug.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local uv = vim.uv
local sock_path = "/dev/shm/nvim_init_dbg.sock"
os.remove(sock_path)

local server = uv.new_pipe(false)
server:bind(sock_path)

local client = nil
local mode = "step"

server:listen(1, function(err)
  assert(not err, err)
  client = uv.new_pipe(false)
  server:accept(client)
end)

-- Block until controller Neovim connects
while not client do
  uv.run("once")
end

local function wait_cmd(payload)
  -- Send JSON payload + newline delimiter
  client:write(vim.json.encode(payload) .. "\n")

  local cmd = nil
  client:read_start(function(err, data)
    assert(not err, err)
    if data then
      local ok, decoded = pcall(vim.json.decode, vim.trim(data))
      if ok and decoded and decoded.action then
        cmd = decoded.action
        client:read_stop()
      end
    end
  end)

  while not cmd do
    uv.run("once")
  end
  mode = cmd
end

debug.sethook(function(_, line)
  local info = debug.getinfo(2, "S")
  local src = info and info.source or ""
  -- Only break inside your config files, skip internal C/runtime noise
  if mode == "step" and src:match("init") then
    -- Collect local variables for rich IDE display
    local locals = {}
    local i = 1
    while true do
      local name, val = debug.getlocal(2, i)
      if not name then break end
      locals[name] = tostring(val)
      i = i + 1
    end

    wait_cmd({
      type = "break",
      file = src:gsub("^@", ""),
      line = line,
      locals = locals,
    })
  end
end, "l")

-- Run your actual init.lua
local config_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h")
vim.opt.runtimepath:prepend(config_dir)
dofile(config_dir .. "/init.lua")
