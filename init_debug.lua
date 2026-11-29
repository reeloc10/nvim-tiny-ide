-- File: init_debug.lua
-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local uv = vim.uv
local sock_path = "/dev/shm/nvim_init_dbg.sock"
os.remove(sock_path)

local server = uv.new_pipe(false)
server:bind(sock_path)

local client = nil
local mode = "step" -- "step" | "next" | "up" | "continue"
local current_depth = 0
local target_depth = 0
local breakpoints = {} -- [file] = { [line] = true }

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
      for line in data:gmatch("[^\r\n]+") do
        local ok, decoded = pcall(vim.json.decode, line)
        if ok and decoded then
          if decoded.action == "set_breakpoint" then
            breakpoints[decoded.file] = breakpoints[decoded.file] or {}
            breakpoints[decoded.file][decoded.line] = true
          elseif decoded.action == "remove_breakpoint" then
            if breakpoints[decoded.file] then
              breakpoints[decoded.file][decoded.line] = nil
            end
          elseif decoded.action == "clear_breakpoints" then
            breakpoints = {}
          elseif decoded.action then
            mode = decoded.action
            if mode == "next" then
              target_depth = current_depth
            elseif mode == "up" then
              target_depth = math.max(0, current_depth - 1)
            end
            resumed = true
            client:read_stop()
          end
        end
      end
    end
  end)

  while not resumed do
    uv.run("once")
  end
end

local cwd = vim.fn.getcwd()

debug.sethook(function(_, line)
  if line < 1 then return end

  local info = debug.getinfo(2, "S")
  if not info then return end

  local src = info.source or ""
  local file = (src:sub(1, 1) == "@") and src:sub(2) or ""

  if file == "" or not vim.startswith(file, cwd) then
    return
  end

  current_depth = get_stack_depth()

  local should_stop = false

  if mode == "continue" then
    if breakpoints[file] and breakpoints[file][line] then
      should_stop = true
    end
  elseif mode == "step" then
    should_stop = true
  elseif mode == "next" then
    if current_depth <= target_depth then
      should_stop = true
    end
  elseif mode == "up" then
    if current_depth < target_depth then
      should_stop = true
    end
  end

  if not should_stop then
    return
  end

  mode = "paused"

  local locals = {}
  local i = 1
  while true do
    local name, val = debug.getlocal(2, i)
    if not name then break end
    if name:sub(1, 1) ~= "(" then
      local t = type(val)
      if t == "table" then
        -- Fully inspect tables into multiline strings so JSON encoding never fails,
        -- but <CR> inspection gets the complete structure!
        locals[name] = vim.inspect(val)
      elseif t == "function" or t == "userdata" or t == "thread" then
        locals[name] = string.format("<%s>", t)
      else
        locals[name] = tostring(val)
      end
    end
    i = i + 1
  end

  -- Collect custom global variables from _G (ignoring standard system builtins/tables)
  local globals = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and not k:match("^[_A-Z]+$") and k ~= "vim" then
      local t = type(v)
      if t == "table" then
        globals[k] = vim.inspect(v)
      elseif t ~= "function" and t ~= "userdata" and t ~= "thread" then
        globals[k] = tostring(v)
      end
    end
  end

  wait_cmd({
    type = "break",
    file = file,
    line = line,
    locals = locals,
    globals = globals,
  })
end, "l")

local config_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h")
vim.opt.runtimepath:prepend(config_dir)
dofile(config_dir .. "/init.lua")
