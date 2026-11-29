-- File: init_debug.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local uv = vim.uv
local sock_path = "/dev/shm/nvim_init_dbg.sock"
os.remove(sock_path)

local server = uv.new_pipe(false)
server:bind(sock_path)

local client = nil
local mode = "step" -- "step" | "next" | "continue"
local current_depth = 0
local target_depth = 0

server:listen(1, function(err)
  assert(not err, err)
  client = uv.new_pipe(false)
  server:accept(client)
end)

while not client do
  uv.run("once")
end

local function get_stack_depth()
  local depth = 0
  while debug.getinfo(depth + 3, "") ~= nil do
    depth = depth + 1
  end
  return depth
end

local function wait_cmd(payload)
  client:write(vim.json.encode(payload) .. "\n")

  local resumed = false
  client:read_start(function(err, data)
    assert(not err, err)
    if data then
      local ok, decoded = pcall(vim.json.decode, vim.trim(data))
      if ok and decoded and decoded.action then
        mode = decoded.action
        if mode == "next" then
          target_depth = current_depth
        end
        resumed = true
        client:read_stop()
      end
    end
  end)

  while not resumed do
    uv.run("once")
  end
end

local cwd = vim.fn.getcwd()

debug.sethook(function(_, line)
  if mode == "continue" or line < 1 then
    return
  end

  local info = debug.getinfo(2, "S")
  if not info then return end

  local src = info.source or ""
  local file = (src:sub(1, 1) == "@") and src:sub(2) or ""

  if file == "" or not vim.startswith(file, cwd) then
    return
  end

  current_depth = get_stack_depth()
  if mode == "next" and current_depth > target_depth then
    return
  end

  local locals = {}
  local i = 1
  while true do
    local name, val = debug.getlocal(2, i)
    if not name then break end
    if name:sub(1, 1) ~= "(" then
      locals[name] = tostring(val)
    end
    i = i + 1
  end

  wait_cmd({
    type = "break",
    file = file,
    line = line,
    locals = locals,
  })
end, "l")

local config_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h")
vim.opt.runtimepath:prepend(config_dir)
dofile(config_dir .. "/init.lua")
