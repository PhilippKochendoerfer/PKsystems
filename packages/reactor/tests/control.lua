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

local function run(c, seconds)
  for _ = 1, seconds do
    now = now + 1
    c:step()
  end
  return c.status
end

local function fill(s)
  return 100 * s.stored / s.capacity
end

test("levels are whole numbers from 0 to 100", function()
  eq(reactor.clamp(-5), 0)
  eq(reactor.clamp(130), 100)
  eq(reactor.clamp(42.6), 43)
end)

test("auto mode starts from where the rods are", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 5000000 })
  r.setAllControlRodLevels(70.0)
  now = now + 1
  local c = controller(r)
  eq(c:step().rods, 70, "at the target: no jump")
end)

test("the buffer settles at the target, production meets use", function()
  now = 0
  local r = sim.new({ clock = clock, load = 600 })
  local c = controller(r)
  local s = run(c, 4000)
  ok(math.abs(fill(s) - 50) < 1, "at 50 %, got " .. fill(s))
  ok(math.abs(s.produced - 600) < 30, "produces about the load, got " .. s.produced)
  ok(math.abs(s.used - 600) < 30, "used about the load, got " .. tostring(s.used))
  ok(not s.full, "not full")
end)

test("another target, and more load, for a bigger reactor", function()
  now = 0
  local r = sim.new({ clock = clock, load = 4000, size = 10 })
  local c = controller(r, { target = 80 })
  local s = run(c, 4000)
  ok(math.abs(fill(s) - 80) < 1, "at 80 %, got " .. fill(s))
  local before = s.rods
  r.setLoad(15000)
  s = run(c, 4000)
  ok(math.abs(fill(s) - 80) < 1, "back at 80 %, got " .. fill(s))
  ok(s.rods < before, "rods out: " .. before .. " -> " .. s.rods)
  c:setTarget(30)
  s = run(c, 4000)
  ok(math.abs(fill(s) - 30) < 1, "at the new target 30 %, got " .. fill(s))
end)

test("too much load: rods out, and back without delay", function()
  now = 0
  local r = sim.new({ clock = clock, load = 5000 })
  local c = controller(r)
  local s = run(c, 2000)
  eq(s.rods, 0, "all out")
  ok(fill(s) < 1, "empty")
  r.setLoad(300)
  s = run(c, 4000)
  ok(math.abs(fill(s) - 50) < 1, "the learning part did not run away, got " .. fill(s))
end)

test("no load: rods in, and a full buffer is noticed", function()
  now = 0
  local r = sim.new({ clock = clock, load = 0, stored = 10000000 })
  r.setAllControlRodLevels(0.0)
  now = now + 1
  local c = controller(r, { mode = "manual", level = 0 })
  local s = run(c, 60)
  ok(s.full, "full while rods are out")
  c:setMode("auto")
  s = run(c, 600)
  eq(s.rods, 100, "all in")
end)

test("manual mode keeps the rods", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 9000000 })
  local c = controller(r, { mode = "manual", level = 30 })
  eq(c:step().rods, 30)
  eq(run(c, 100).rods, 30)
  c:setMode("manual", 55)
  eq(c:step().rods, 55)
  c:setMode("auto")
  run(c, 10)
  local now_ = c.status.rods
  c:setMode("manual")
  eq(c.level, now_, "without a level, where they are")
end)

test("the yield is higher when the reactor runs cooler", function()
  now = 0
  local r = sim.new({ clock = clock, load = 400 })
  local c = controller(r)
  local low = run(c, 4000).efficiency
  r.setLoad(1600)
  local high = run(c, 4000).efficiency
  ok(low and high, "measured")
  ok(low > high, "less load, more RF per mB: " .. low .. " > " .. high)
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
  r.getEnergyStored = function() return nil, "java.lang.Exception: Unable to access reactor" end
  c = controller(r)
  ok(c:step().error:find("Unable to access"), "nil and a message, as the port gives")
  r = sim.new({ clock = clock })
  r.getEnergyStored = function() error("boom") end
  c = controller(r)
  ok(c:step().error:find("boom"), "an error raised by a call")
  r = sim.new({ clock = clock })
  r.getControlRodLevel = function() return nil end
  c = controller(r)
  ok(c:step().error:find("getControlRodLevel"), "nil without a message: no crash")
end)

test("the simulated port behaves as the real one", function()
  now = 0
  local r = sim.new({ clock = clock })
  eq(r.getControlRodLevel(0.0), 100, "a float index")
  local value, why = r.getControlRodLevel(4.0)
  ok(value == nil and why:find("out of bounds"), "index starts at 0, 4 rods")
  r.setAllControlRodLevels(40.0)
  eq(r.getControlRodLevel(0.0), 100, "not yet: on the next server tick")
  now = now + 0.05
  eq(r.getControlRodLevel(0.0), 40, "a tick later")
  r.setAllControlRodLevels(101.0)
  now = now + 1
  eq(r.getControlRodLevel(0.0), 40, "outside 0-100: nothing happens")
  ok(r.serverLog[#r.serverLog]:find("valid range"), "only the server log knows")
  value, why = r.setAllControlRodLevels()
  ok(value == nil and why:find("Insufficient"), "no argument: nil and a message")
  if math.type then -- Lua 5.3: integers are not floats
    value, why = r.getControlRodLevel(0)
    ok(value == nil and why:find("expected Number"), "an integer index: nil and a message")
    r.setAllControlRodLevels(20)
    now = now + 1
    eq(r.getControlRodLevel(0.0), 40, "an integer level: nothing happens")
    ok(r.serverLog[#r.serverLog]:find("expected Number"), "only the server log knows")
  end
end)

test("the controller sends floats, so the rods really move", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 9000000 })
  local c = controller(r, { mode = "manual", level = 30 })
  c:step()
  now = now + 1
  eq(c:step().rods, 30, "read back from the port")
  eq(#r.serverLog, 0, "no errors on the server")
end)
