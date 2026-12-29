-- pk.reactor: regulates a passively cooled Extreme Reactors reactor.
--
--   local reactor = require("pk.reactor")
--   local c = reactor.new({ find = function() return proxy end })
--   c:step()                 -- measure, then set the control rods
--   c:setMode("manual", 30)  -- rods stay at 30 %; c:setMode("auto")
--   c.status                 -- what the last step measured
--
-- In auto mode the rods go in as far as the energy buffer is full: an
-- empty buffer means rods out (full power), a full one rods in. The
-- buffer then settles where production meets use.
--
-- Facts about the mod (read in ExtremeReactors 1.12.2-0.4.5.68,
-- ReactorComputer and MultiblockReactor): component "br_reactor"; the
-- buffer holds 10,000,000 RF whatever the size; while active the reactor
-- burns fuel even when the buffer is full and the surplus is lost; rod
-- levels outside 0-100 raise an error; nothing in the mod damages the
-- world when the reactor is hot, heat only lowers its output.
--
-- Nothing here prints or asks anything. reactord runs a controller and
-- keeps it in reactor.running for the reactor command.

local filesystem = require("filesystem")
local serialization = require("serialization")

local reactor = {}

reactor.CONFIG = "/etc/pk/reactor.cfg"

-- The controller of reactord, when it runs on this computer.
reactor.running = nil

---------------------------------------------------------------- settings

-- The settings: mode = "auto" | "manual", level = 0-100 (manual mode),
-- address = "..." (which br_reactor; nil: the only one), sim = true
-- (a simulated reactor, for tests), interval = seconds between steps.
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

---------------------------------------------------------------- control

-- A whole number from 0 to 100.
function reactor.clamp(level)
  level = math.floor(level + 0.5)
  return math.max(0, math.min(100, level))
end

-- The rod level for a buffer: as many percent in as it is full.
function reactor.autoLevel(stored, capacity)
  if not capacity or capacity <= 0 then
    return 100
  end
  return reactor.clamp(100 * stored / capacity)
end

local Controller = {}
Controller.__index = Controller

-- options.find: returns the reactor proxy, or nil and a reason; called
-- at every step, so a reactor built or connected later is found.
-- options.clock: seconds, for the energy used (default computer.uptime).
-- options.mode, options.level: as in the settings.
function reactor.new(options)
  local c = setmetatable({}, Controller)
  c.find = options.find
  c.clock = options.clock or require("computer").uptime
  c.mode = options.mode == "manual" and "manual" or "auto"
  c.level = options.level and reactor.clamp(options.level) or nil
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
end

-- The level the rods should have now, or nil to leave them.
function Controller:target(s)
  if self.mode == "manual" then
    return self.level
  end
  return reactor.autoLevel(s.stored, s.capacity)
end

local function measure(r)
  local s = {}
  s.connected = r.getConnected()
  if not s.connected then
    return nil, "the computer port is not connected to a reactor"
  end
  if not r.getMultiblockAssembled() then
    return nil, "the reactor is not assembled"
  end
  if r.isActivelyCooled() then
    return nil, "actively cooled reactors (with turbines) are not supported yet"
  end
  s.active = r.getActive()
  s.stored = r.getEnergyStored()
  s.capacity = r.getEnergyCapacity()
  s.produced = r.getEnergyProducedLastTick()
  s.rodCount = r.getNumberOfControlRods()
  if s.rodCount < 1 then
    return nil, "the reactor has no control rods"
  end
  s.rods = r.getControlRodLevel(0)
  s.fuelTemperature = r.getFuelTemperature()
  s.casingTemperature = r.getCasingTemperature()
  s.fuel = r.getFuelAmount()
  s.fuelMax = r.getFuelAmountMax()
  s.waste = r.getWasteAmount()
  s.fuelUsed = r.getFuelConsumedLastTick()
  return s
end

-- One step: measure, set the rods, keep the status. Never raises: an
-- error of the reactor ends up in status.error.
function Controller:step()
  local r, why = self.find()
  if not r then
    self.status = { error = why or "no reactor found" }
    self.last = nil
    return self.status
  end
  local good, s, reason = pcall(measure, r)
  if not good or not s then
    self.status = { error = tostring(s or reason) }
    self.last = nil
    return self.status
  end
  -- Energy used per tick: produced minus what stayed in the buffer.
  -- A Minecraft second has 20 ticks.
  local now = self.clock()
  if self.last and now > self.last.time then
    local ticks = (now - self.last.time) * 20
    s.used = math.max(0, s.produced - (s.stored - self.last.stored) / ticks)
  end
  self.last = { time = now, stored = s.stored }

  local level = self:target(s)
  if level and level ~= s.rods then
    local set, err = pcall(r.setAllControlRodLevels, level)
    if set then
      s.rods = level
    else
      s.error = tostring(err)
    end
  end
  s.mode, s.level = self.mode, self.level
  self.status = s
  return s
end

return reactor
