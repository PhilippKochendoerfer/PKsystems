-- pk.reactor: regulates a passively cooled Extreme Reactors reactor.
--
--   local reactor = require("pk.reactor")
--   local c = reactor.new({ find = function() return proxy end })
--   c:step()                 -- measure, then set the control rods
--   c:setTarget(50)          -- auto mode keeps the buffer at 50 %
--   c:setMode("manual", 30)  -- rods stay at 30 %; c:setMode("auto")
--   c.status                 -- what the last step measured
--
-- Auto mode keeps the energy buffer at a target, 50 % unless set. It
-- wants the reactor to make what is used, plus what the buffer lacks
-- spread over `response` seconds (60 unless set), and sets the rods for
-- that at once: from how many RF/t each open rod percent makes, which it
-- learns whenever production is steady. Until then it opens the rods by
-- PROBE percent and waits. With several rods the level has fractions:
-- some rods go one percent deeper than the others.
--
-- Facts about the mod (read in ExtremeReactors 1.12.2-0.4.5.68,
-- ReactorComputer, MultiblockReactor and RadiationHelper): component
-- "br_reactor"; the buffer holds 10,000,000 RF whatever the size; while
-- active the reactor burns fuel even when the buffer is full, and the
-- surplus is lost; rod levels outside 0-100 raise an error; nothing in
-- the mod damages the world when the reactor is hot: hot fuel only makes
-- less energy from the same fuel.
--
-- Nothing here prints or asks anything. reactord runs a controller and
-- keeps it in reactor.running for the reactor command.

local filesystem = require("filesystem")
local serialization = require("serialization")

local reactor = {}

reactor.CONFIG = "/etc/pk/reactor.cfg"

reactor.TARGET = 50    -- percent of the buffer
reactor.RESPONSE = 60  -- seconds over which auto mode makes up a gap
reactor.STEADY = 0.005 -- production is steady below this share of change a second
reactor.LEARN = 20     -- seconds the RF/t per open rod percent is averaged over
reactor.PROBE = 10     -- rod percent opened while that is not known
reactor.PARTS = 10     -- at most so many steps between two rod percents
reactor.AVERAGE = 60   -- seconds the efficiency is averaged over

-- The controller of reactord, when it runs on this computer.
reactor.running = nil

---------------------------------------------------------------- settings

-- The settings: mode = "auto" | "manual", target = 0-100 (auto mode),
-- level = 0-100 (manual mode), address = "..." (which br_reactor; nil:
-- the only one), sim = true (a simulated reactor, for tests), interval =
-- seconds between steps, response = seconds over which auto mode makes
-- up a gap (smaller: faster, larger: calmer).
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
-- target = 0-100, level = 0-100, response = seconds }; manual without a
-- level keeps the rods where they are. Returns true, or nil and why.
function reactor.change(changes)
  local config = reactor.readConfig()
  local c = reactor.running
  if changes.target then
    config.target = reactor.clamp(changes.target)
    if c then c:setTarget(config.target) end
  end
  if changes.response then
    config.response = reactor.response(changes.response)
    if c then c.response = config.response end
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

-- Seconds over which auto mode makes up a gap: at least 5.
function reactor.response(seconds)
  return math.max(5, math.floor(tonumber(seconds) + 0.5))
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
-- options.mode, .target, .level, .response: as in the settings.
function reactor.new(options)
  local c = setmetatable({}, Controller)
  c.find = options.find
  c.clock = options.clock or require("computer").uptime
  c.mode = options.mode == "manual" and "manual" or "auto"
  c.target = tonumber(options.target) and reactor.clamp(options.target) or reactor.TARGET
  c.level = tonumber(options.level) and reactor.clamp(options.level) or nil
  c.response = tonumber(options.response) and reactor.response(options.response)
    or reactor.RESPONSE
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

function Controller:setTarget(target)
  self.target = reactor.clamp(target)
end

-- The level the rods should have now, 0-100, with fractions in auto
-- mode. level: where they are.
function Controller:control(s, dt, level)
  if self.mode == "manual" then
    return self.level or level
  end
  local open = 100 - level
  local steady = self.produced and dt > 0 and s.produced > 0
    and math.abs(s.produced - self.produced) <= reactor.STEADY * s.produced * dt
  self.produced = s.produced
  if steady and open >= 1 then
    local perPercent = s.produced / open
    self.perPercent = self.perPercent
      and self.perPercent + (perPercent - self.perPercent) * math.min(1, dt / reactor.LEARN)
      or perPercent
  end
  if not s.used then
    return level -- the first step: no jump
  end
  local gap = self.target / 100 * s.capacity - s.stored
  local want = s.used + gap / (self.response * 20) -- RF per tick
  if not self.perPercent then
    if open < 1 and want > 0 then
      return 100 - reactor.PROBE
    end
    return level -- wait until production is steady
  end
  return limit(100 - math.max(0, want) / self.perPercent)
end

-- Sets the rods to level: of n rods, some go one percent deeper, so
-- there are n steps (at most PARTS) from one percent to the next.
-- Calls the port
-- only when something changes. Keeps the level in self.exact and what
-- rod 0 has then in self.rod0.
function Controller:setRods(r, level, n)
  local parts = self.coarse and 1 or math.max(1, math.min(n, reactor.PARTS))
  local low = math.floor(level)
  local deeper = math.floor((level - low) * parts + 0.5)
  if deeper >= parts then
    low, deeper = low + 1, 0
  end
  if low >= 100 then
    low, deeper = 100, 0
  end
  local exact = low + deeper / parts
  if exact == self.exact then
    return
  end
  self.exact, self.rod0 = nil, nil -- unknown while they move
  r.setAllControlRodLevels(low)
  for i = 0, deeper - 1 do
    if not pcall(r.setControlRodLevel, i, low + 1) then
      self.coarse = true -- the port cannot set single rods: whole percents
      low = reactor.clamp(level)
      r.setAllControlRodLevels(low)
      exact, deeper = low, 0
      break
    end
  end
  self.exact, self.rod0 = exact, deeper > 0 and low + 1 or low
end

local function measure(r)
  local s = {}
  if not r.getConnected() then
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
  if not s.capacity or s.capacity <= 0 then
    return nil, "the reactor reports no energy capacity"
  end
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
  self.last, self.averages, self.produced = nil, nil, nil
  self.exact, self.rod0, self.perPercent = nil, nil, nil
  return self.status
end

-- One step: measure, set the rods, keep the status. Never raises: an
-- error of the reactor ends up in status.error.
function Controller:step()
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

  if self.exact and s.rods ~= self.rod0 then
    self.exact, self.rod0 = nil, nil -- moved from elsewhere
  end
  local level = self:control(s, dt, self.exact or s.rods)
  local set, err = pcall(self.setRods, self, r, level, s.rodCount)
  if not set then
    s.error = tostring(err)
  end
  s.exact = self.exact or s.rods -- how deep the rods are on average
  s.rods = reactor.clamp(s.exact)
  s.mode, s.target, s.level = self.mode, self.target, self.level
  self.status = s
  return s
end

return reactor
