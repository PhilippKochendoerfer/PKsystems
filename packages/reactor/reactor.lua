-- pk.reactor: regulates a passively cooled Extreme Reactors reactor.
--
--   local reactor = require("pk.reactor")
--   local c = reactor.new({ find = function() return proxy end })
--   c:step()                 -- measure, then set the control rods
--   c:setTarget(50)          -- auto mode keeps the buffer at 50 %
--   c:setMode("manual", 30)  -- rods stay at 30 %; c:setMode("auto")
--   c.status                 -- what the last step measured
--
-- Auto mode keeps the energy buffer at a target, 50 % unless set: a PI
-- controller. Above the target the rods go in at once by kp per percent
-- (the quick part); while the buffer is off target, their base level
-- moves by ki per percent and second (the learning part), until the
-- rods sit where production meets use.
--
-- Facts about the mod (read in ExtremeReactors 1.12.2-0.4.5.68,
-- ReactorComputerPeripheral, MultiblockReactor and RadiationHelper, with
-- ZeroCore 1.12.2-0.1.2.9 and OpenComputers master-MC1.12): component
-- "br_reactor"; the buffer holds 10,000,000 RF whatever the size; while
-- active the reactor burns fuel even when the buffer is full, and the
-- surplus is lost; nothing in the mod damages the world when the
-- reactor is hot: hot fuel only makes less energy from the same fuel.
--
-- Calling the port (read there, and tested in game with Lua 5.3):
-- - Numbers must be floats: 0.0, not 0. OpenComputers passes a Lua
--   integer as a Java Long, and ZeroCore accepts only a Double.
-- - A failing call does not raise an error: it returns nil and a message
--   (ZeroCore wraps every error in a RuntimeException).
-- - Calls that set something run on the next server tick and return
--   nothing; their errors, e.g. a level outside 0-100, only go to the
--   server log.
--
-- Nothing here prints or asks anything. reactord runs a controller and
-- keeps it in reactor.running for the reactor command.

local filesystem = require("filesystem")
local serialization = require("serialization")

local reactor = {}

reactor.CONFIG = "/etc/pk/reactor.cfg"

reactor.TARGET = 50 -- percent of the buffer
reactor.KP = 2      -- rod percent per buffer percent off target
reactor.KI = 0.005  -- rod percent per buffer percent and second
reactor.AVERAGE = 60 -- seconds the efficiency is averaged over

-- The controller of reactord, when it runs on this computer.
reactor.running = nil

---------------------------------------------------------------- settings

-- The settings: mode = "auto" | "manual", target = 0-100 (auto mode),
-- level = 0-100 (manual mode), address = "..." (which br_reactor; nil:
-- the only one), sim = true (a simulated reactor, for tests), interval =
-- seconds between steps, kp and ki (how strongly auto mode reacts).
function reactor.readConfig()
  local file = io.open(reactor.CONFIG)
  if not file then
    return {}
  end
  local text = file:read("*a")
  file:close()
  return serialization.unserialize(text) or {}
end

function reactor.writeConfig(config)
  filesystem.makeDirectory(filesystem.path(reactor.CONFIG))
  local file, reason = io.open(reactor.CONFIG, "w")
  if not file then
    return nil, reason
  end
  file:write(serialization.serialize(config))
  file:close()
  return true
end

-- A whole number from 0 to 100.
function reactor.clamp(level)
  level = math.floor(level + 0.5)
  return math.max(0, math.min(100, level))
end

-- Changes the mode, target or manual level: in the settings, and in
-- reactord if it runs, at once. changes: { mode = "auto" | "manual",
-- target = 0-100, level = 0-100 }; manual without a level keeps the
-- rods where they are. Returns true, or nil and why.
function reactor.change(changes)
  local config = reactor.readConfig()
  local c = reactor.running
  if changes.target then
    config.target = reactor.clamp(changes.target)
    if c then c:setTarget(config.target) end
  end
  if changes.mode == "manual" then
    local level = changes.level or (c and c.status.rods) or config.level
    if not level then
      return nil, "no rod level given and none known"
    end
    config.mode, config.level = "manual", reactor.clamp(level)
    if c then c:setMode("manual", config.level) end
  elseif changes.mode == "auto" then
    config.mode = "auto"
    if c then c:setMode("auto") end
  elseif changes.level then
    config.level = reactor.clamp(changes.level)
    if c then c.level = config.level end -- used once in manual mode
  end
  local ok, why = reactor.writeConfig(config)
  if not ok then
    return nil, "cannot save " .. reactor.CONFIG .. ": " .. tostring(why)
  end
  if c and (changes.mode or changes.level) then
    c:step() -- move the rods at once
  end
  return true
end

-- 1234567 -> "1,234,567"
function reactor.format(n)
  local text = tostring(math.floor(n + 0.5))
  local sign, digits = text:match("^(-?)(%d+)$")
  if not digits then
    return text
  end
  return sign .. digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

---------------------------------------------------------------- control

local function limit(x)
  return math.max(0, math.min(100, x))
end

local Controller = {}
Controller.__index = Controller

-- options.find: returns the reactor proxy, or nil and a reason; called
-- at every step, so a reactor built or connected later is found.
-- options.clock: seconds (default computer.uptime).
-- options.mode, .target, .level, .kp, .ki: as in the settings.
function reactor.new(options)
  local c = setmetatable({}, Controller)
  c.find = options.find
  c.clock = options.clock or require("computer").uptime
  c.mode = options.mode == "manual" and "manual" or "auto"
  c.target = tonumber(options.target) and reactor.clamp(options.target) or reactor.TARGET
  c.level = tonumber(options.level) and reactor.clamp(options.level) or nil
  c.kp = tonumber(options.kp) or reactor.KP
  c.ki = tonumber(options.ki) or reactor.KI
  c.status = { error = "not measured yet" }
  return c
end

function Controller:setMode(mode, level)
  self.mode = mode == "manual" and "manual" or "auto"
  if level then
    self.level = reactor.clamp(level)
  elseif self.mode == "manual" then
    self.level = self.status.rods or self.level -- where they are now
  end
  self.base = nil -- auto mode starts again from where the rods are
end

function Controller:setTarget(target)
  self.target = reactor.clamp(target)
end

-- The level the rods should have now.
function Controller:control(s, dt)
  if self.mode == "manual" then
    return self.level or s.rods
  end
  local off = 100 * s.stored / s.capacity - self.target
  if not self.base then
    self.base = limit(s.rods - self.kp * off) -- no jump when starting
  end
  self.base = limit(self.base + self.ki * off * dt)
  return reactor.clamp(self.base + self.kp * off)
end

-- A call to the port that must give a value: raises the port's message
-- when it gives nil and a message instead.
local function get(r, name, ...)
  local value, why = r[name](...)
  if value == nil then
    error(name .. ": " .. tostring(why or "no answer"), 0)
  end
  return value
end

local function measure(r)
  local s = {}
  if not get(r, "getConnected") then
    return nil, "the computer port is not connected to a reactor"
  end
  if not get(r, "getMultiblockAssembled") then
    return nil, "the reactor is not assembled"
  end
  if get(r, "isActivelyCooled") then
    return nil, "actively cooled reactors (with turbines) are not supported yet"
  end
  s.active = get(r, "getActive")
  s.stored = get(r, "getEnergyStored")
  s.capacity = get(r, "getEnergyCapacity")
  if s.capacity <= 0 then
    return nil, "the reactor reports no energy capacity"
  end
  s.produced = get(r, "getEnergyProducedLastTick")
  s.rodCount = get(r, "getNumberOfControlRods")
  if s.rodCount < 1 then
    return nil, "the reactor has no control rods"
  end
  s.rods = get(r, "getControlRodLevel", 0.0) -- a float, see above
  s.fuelTemperature = get(r, "getFuelTemperature")
  s.casingTemperature = get(r, "getCasingTemperature")
  s.fuel = get(r, "getFuelAmount")
  s.fuelMax = get(r, "getFuelAmountMax")
  s.waste = get(r, "getWasteAmount")
  s.fuelUsed = get(r, "getFuelConsumedLastTick")
  return s
end

-- Averages over about reactor.AVERAGE seconds.
function Controller:average(s, dt)
  local a = self.averages
  if not a or dt <= 0 then
    a = a or { produced = s.produced, fuelUsed = s.fuelUsed }
  else
    local share = math.min(1, dt / reactor.AVERAGE)
    a.produced = a.produced + (s.produced - a.produced) * share
    a.fuelUsed = a.fuelUsed + (s.fuelUsed - a.fuelUsed) * share
  end
  self.averages = a
  if a.fuelUsed > 0 then
    s.efficiency = a.produced / a.fuelUsed -- RF per mB of fuel
  end
end

local function fail(self, why)
  self.status = { error = tostring(why) }
  self.last, self.base, self.averages = nil, nil, nil
  return self.status
end

-- One step: measure, set the rods, keep the status. Never raises: an
-- error of the reactor, or of this code, ends up in status.error, so
-- reactord goes on.
function Controller:step()
  local good, result = pcall(self.measureAndSet, self)
  if good then
    return result
  end
  return fail(self, result)
end

function Controller:measureAndSet()
  local r, why = self.find()
  if not r then
    return fail(self, why or "no reactor found")
  end
  local good, s, reason = pcall(measure, r)
  if not good or not s then
    return fail(self, s or reason)
  end
  local now = self.clock()
  local dt = self.last and math.max(0, now - self.last.time) or 0
  -- Energy used per tick: produced minus what stayed in the buffer. A
  -- Minecraft second has 20 ticks. With a full buffer this is only an
  -- upper bound: the surplus is lost, and counted as used.
  if dt > 0 then
    s.used = math.max(0, s.produced - (s.stored - self.last.stored) / (dt * 20))
  end
  s.full = s.stored >= s.capacity - math.max(1, s.produced)
  self.last = { time = now, stored = s.stored }
  self:average(s, dt)

  local level = self:control(s, dt)
  if level ~= s.rods then
    -- A float, see above. The rods move on the next server tick; the
    -- next step reads where they are.
    local set, err = pcall(r.setAllControlRodLevels, level + 0.0)
    if set then
      s.rods = level
    else
      s.error = tostring(err)
    end
  end
  s.mode, s.target, s.level = self.mode, self.target, self.level
  self.status = s
  return s
end

return reactor
