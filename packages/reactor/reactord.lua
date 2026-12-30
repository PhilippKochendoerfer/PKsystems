-- reactord: regulates the reactor as an OpenOS rc service.
--
--   rc reactord start | stop | status      (or: reactor on | off)
--
-- OpenOS loads this file from /etc/rc.d/ and calls its global functions
-- (read in OpenOS 1.8.9, bin/rc.lua). start must not block: it only
-- starts a timer, which then runs inside whichever program pulls
-- signals (lib/event.lua).
--
-- Settings in /etc/pk/reactor.cfg, see pk.reactor.readConfig.

local component = require("component")
local event = require("event")
local reactor = require("pk.reactor")

local timer = nil

-- The reactor to regulate, or nil and why.
local function finder(config)
  if config.sim then
    local r = require("pk.reactor.sim").new()
    return function() return r end, r
  end
  return function()
    if config.address then
      local ok, r = pcall(component.proxy, config.address)
      if ok and r and r.type == "br_reactor" then
        return r
      end
      return nil, "no reactor with address " .. config.address
    end
    local found = {}
    for address in component.list("br_reactor") do
      found[#found + 1] = address
    end
    if #found == 0 then
      return nil, "no reactor found: connect a Reactor Computer Port"
    elseif #found > 1 then
      return nil, #found .. " reactors found: choose one with reactor on --address=ADDRESS"
    end
    return component.proxy(found[1])
  end
end

function start()
  if reactor.running then
    io.stderr:write("reactord is running already\n")
    return
  end
  local config = reactor.readConfig()
  local find, simulated = finder(config)
  local c = reactor.new({ find = find, mode = config.mode, target = config.target,
    level = config.level, kp = config.kp, ki = config.ki })
  c.sim = simulated
  c:step()
  timer = event.timer(tonumber(config.interval) or 1, function() c:step() end, math.huge)
  reactor.running = c
end

function stop()
  if timer then
    event.cancel(timer)
    timer = nil
  end
  reactor.running = nil
end

function status()
  local c = reactor.running
  if not c then
    print("reactord is not running")
  elseif c.status.error then
    print("reactord runs (" .. c.mode .. "): " .. c.status.error)
  elseif c.mode == "auto" then
    print("reactord runs (auto, target " .. c.target .. " %), rods " .. c.status.rods .. " %")
  else
    print("reactord runs (manual), rods " .. c.status.rods .. " %")
  end
end
