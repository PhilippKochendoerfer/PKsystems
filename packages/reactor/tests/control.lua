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
  r.setAllControlRodLevels(70)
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

-- Seconds until the buffer stays within 1 % of the target, and the most
-- it went over, in seconds steps from now.
local function settle(c, seconds)
  local last, over = 0, -100
  for t = 1, seconds do
    now = now + 1
    local f = fill(c:step())
    over = math.max(over, f - c.target)
    if math.abs(f - c.target) > 1 then last = t end
  end
  return last, over
end

test("a new target is reached within minutes, without running over", function()
  now = 0
  local r = sim.new({ clock = clock, load = 600, stored = 5000000 })
  local c = controller(r)
  run(c, 1000)
  c:setTarget(80)
  local t, over = settle(c, 1500)
  ok(t < 600, "within 10 minutes, took " .. t .. " s")
  ok(over < 4, "at most a few percent over, went " .. over)
end)

test("a big reactor reaches its target fast", function()
  now = 0
  local r = sim.new({ clock = clock, load = 12000, size = 20, rods = 80 })
  local c = controller(r)
  local t, over = settle(c, 2000)
  ok(t < 300, "within 5 minutes, took " .. t .. " s")
  ok(over < 2, "went over by " .. over)
end)

test("a slow reactor settles with a calmer response", function()
  now = 0
  local r = sim.new({ clock = clock, load = 600, delay = 60, stored = 5000000 })
  local c = controller(r, { response = 120 })
  run(c, 1000)
  c:setTarget(80)
  local t, over = settle(c, 2000)
  ok(t < 900, "settles, took " .. t .. " s")
  ok(over < 2, "went over by " .. over)
end)

test("a shorter response reaches a new target sooner", function()
  local function time(response)
    now = 0
    local r = sim.new({ clock = clock, load = 600, stored = 5000000 })
    local c = controller(r, { response = response })
    run(c, 1000)
    c:setTarget(70)
    return (settle(c, 2000))
  end
  local fast, slow = time(30), time(120)
  ok(fast < slow, "30 s: " .. fast .. " s, 120 s: " .. slow .. " s")
end)

test("single rods give steps finer than a percent", function()
  now = 0
  local r = sim.new({ clock = clock, rods = 10 })
  local c = controller(r)
  c:setRods(r, 42.3, 10)
  eq(c.exact, 42.3)
  eq(r.getControlRodLevel(0), 43)
  eq(r.getControlRodLevel(2), 43)
  eq(r.getControlRodLevel(3), 42)
  eq(r.getControlRodLevel(9), 42)
  c:setRods(r, 99.97, 10)
  eq(r.getControlRodLevel(9), 100, "rounded up to a whole percent")
end)

test("a port without single rods gets whole percents", function()
  now = 0
  local r = sim.new({ clock = clock, rods = 10 })
  r.setControlRodLevel = function() error("no such method") end
  local c = controller(r)
  c:setRods(r, 42.3, 10)
  eq(c.exact, 42)
  eq(r.getControlRodLevel(0), 42)
  eq(r.getControlRodLevel(9), 42)
end)

test("rods moved from elsewhere are noticed", function()
  now = 0
  local r = sim.new({ clock = clock, stored = 5000000 })
  local c = controller(r, { mode = "manual", level = 30 })
  run(c, 5)
  r.setAllControlRodLevels(60)
  eq(run(c, 1).rods, 30, "set back to the manual level")
end)

test("no load: rods in, and a full buffer is noticed", function()
  now = 0
  local r = sim.new({ clock = clock, load = 0, stored = 10000000 })
  r.setAllControlRodLevels(0)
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
