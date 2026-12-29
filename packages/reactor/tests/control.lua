-- Tests of pk.reactor with pk.reactor.sim. Run on the PC:
--   python tools/net/net.py reactor

local now = 0
local function clock() return now end
provide("computer", { uptime = clock })
provide("filesystem", { makeDirectory = function() end, path = function(p) return p end })
provide("serialization", { serialize = tostring, unserialize = function() return {} end })

local reactor = require("pk.reactor")
local sim = require("pk.reactor.sim")

local function controller(r, options)
  options = options or {}
  options.find = function() return r end
  options.clock = clock
  return reactor.new(options)
end

test("the rods go in as far as the buffer is full", function()
  eq(reactor.autoLevel(0, 10000000), 0)
  eq(reactor.autoLevel(5000000, 10000000), 50)
  eq(reactor.autoLevel(10000000, 10000000), 100)
  eq(reactor.autoLevel(10, 0), 100, "no capacity")
  eq(reactor.clamp(-5), 0)
  eq(reactor.clamp(130), 100)
  eq(reactor.clamp(42.6), 43)
end)

test("auto mode sets the rods from the buffer", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 2500000 })
  local c = controller(r)
  local s = c:step()
  eq(s.error, nil)
  eq(s.rods, 25)
  eq(r.getControlRodLevel(0), 25)
end)

test("the buffer settles where production meets use", function()
  now = 0
  local r = sim.new({ clock = clock, load = 600 })
  local c = controller(r)
  for _ = 1, 3000 do
    now = now + 1
    c:step()
  end
  local s = c.status
  ok(s.stored > 0 and s.stored < s.capacity, "neither empty nor full")
  ok(math.abs(s.produced - 600) < 30, "produces about the load, got " .. s.produced)
  ok(math.abs(s.used - 600) < 30, "used about the load, got " .. tostring(s.used))
end)

test("more load lets the rods out", function()
  now = 0
  local r = sim.new({ clock = clock, load = 400 })
  local c = controller(r)
  for _ = 1, 3000 do now = now + 1; c:step() end
  local before = c.status.rods
  r.setLoad(1600)
  for _ = 1, 3000 do now = now + 1; c:step() end
  ok(c.status.rods < before, "rods out: " .. before .. " -> " .. c.status.rods)
end)

test("manual mode keeps the rods", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 9000000 })
  local c = controller(r, { mode = "manual", level = 30 })
  eq(c:step().rods, 30)
  c:setMode("auto")
  eq(c:step().rods, 90)
  c:setMode("manual")
  eq(c.level, 90, "without a level, where they are")
  now = 100
  eq(c:step().rods, 90)
end)

test("reactor errors end up in the status", function()
  local c = controller(nil)
  eq(c:step().error, "no reactor found")
  local r = sim.new({ clock = clock })
  r.isActivelyCooled = function() return true end
  c = controller(r)
  ok(c:step().error:find("not supported"), "actively cooled")
  r = sim.new({ clock = clock })
  r.getConnected = function() return false end
  c = controller(r)
  ok(c:step().error:find("not connected"), "not connected")
  r = sim.new({ clock = clock })
  r.getEnergyStored = function() error("Unable to access reactor - port is not connected") end
  c = controller(r)
  ok(c:step().error:find("Unable to access"), "an error raised by a call")
end)

test("the simulated port refuses levels outside 0-100, as the real one", function()
  local r = sim.new({ clock = clock })
  ok(not pcall(r.setAllControlRodLevels, 101))
  ok(not pcall(r.setAllControlRodLevels, -1))
  ok(not pcall(r.getControlRodLevel, 4), "index starts at 0, 4 rods")
  ok(pcall(r.getControlRodLevel, 0))
end)
