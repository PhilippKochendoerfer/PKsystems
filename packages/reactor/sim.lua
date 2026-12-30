-- pk.reactor.sim: a simulated passively cooled reactor, for tests where
-- Extreme Reactors is not installed (Ocelot, the PC).
--
--   local sim = require("pk.reactor.sim")
--   local r = sim.new()        -- the same calls as component br_reactor
--   r.setLoad(800)             -- what the machines take, RF per tick
--
-- Only the calls pk.reactor uses, with the same results and errors as
-- the real port (read in ExtremeReactors 1.12.2-0.4.5.68). The physics
-- is made up and much simpler: heat follows the rods with a delay, the
-- output follows the heat. Only the heat brake is the mod's own formula
-- (RadiationHelper.radiate): hot fuel makes less heat from the same
-- fuel, so a cooler reactor gets more RF out of each mB.

local sim = {}

local CAPACITY = 10000000 -- RF, as the real buffer
local HEAT = 4000         -- degrees above 20 with all rods out, before the brake
local RF_PER_DEGREE = 0.94 -- RF per tick and degree above 20: ~2000 at full power
local FUEL = 0.05         -- mB per tick with all rods out
local DELAY = 10          -- seconds until heat has moved about two thirds (default)

-- The heat brake of the mod: 1 when cold, about 0.6 at 2000 degrees.
local function brake(heat)
  return 1 - 0.95 * math.exp(-10 * math.exp(-0.0012 * heat))
end

-- options.clock: seconds (default computer.uptime); options.load: RF per
-- tick taken by the machines (default 600); options.stored: RF at start;
-- options.size: a bigger reactor, as many times the RF and fuel (default 1);
-- options.delay: seconds the heat takes (default 10), a slower reactor;
-- options.rods: how many control rods (default 4).
function sim.new(options)
  options = options or {}
  local clock = options.clock or require("computer").uptime
  local size = options.size or 1
  local delay = options.delay or DELAY
  local count = options.rods or 4
  local rods = {}
  for i = 0, count - 1 do
    rods[i] = 100
  end
  local state = {
    active = true,
    heat = 20,
    stored = options.stored or 0,
    load = options.load or 600,
    produced = 0,
    fuel = 6000,
    waste = 0,
    fuelUsed = 0,
    time = clock(),
  }

  -- Moves the simulation forward to now, in steps of at most a second.
  local function advance()
    local now = clock()
    while state.time < now do
      local dt = math.min(1, now - state.time)
      state.time = state.time + dt
      local ticks = dt * 20
      local inserted = 0
      for i = 0, count - 1 do
        inserted = inserted + rods[i]
      end
      local power = state.active and (100 - inserted / count) / 100 or 0
      local goal = 20 + HEAT * power * brake(state.heat)
      state.heat = state.heat + (goal - state.heat) * math.min(1, dt / delay)
      state.produced = state.active and size * RF_PER_DEGREE * (state.heat - 20) or 0
      state.stored = state.stored + state.produced * ticks
      state.stored = math.min(CAPACITY, state.stored) -- the surplus is lost
      state.stored = math.max(0, state.stored - state.load * ticks)
      state.fuelUsed = size * FUEL * power
      local burned = math.min(state.fuel, state.fuelUsed * ticks)
      state.fuel, state.waste = state.fuel - burned, state.waste + burned
    end
  end

  local function get(key)
    return function()
      advance()
      return state[key]
    end
  end

  local function rodIndex(i)
    if type(i) ~= "number" then
      error("Invalid argument 0, expected Number")
    end
    i = math.floor(i + 0.5)
    if i < 0 or i >= count then
      error(string.format("Invalid argument %d, control rod index is out of bounds", i))
    end
    return i
  end

  local function rodLevel(n)
    if type(n) ~= "number" then
      error("Invalid argument 0, expected Number")
    end
    n = math.floor(n + 0.5)
    if n < 0 or n > 100 then
      error("Invalid argument 0, valid range is 0 : 100")
    end
    return n
  end

  local r = { type = "br_reactor", address = "simulated", simulated = true }
  r.getConnected = function() return true end
  r.getMultiblockAssembled = function() return true end
  r.isActivelyCooled = function() return false end
  r.getActive = get("active")
  r.setActive = function(on)
    if type(on) ~= "boolean" then
      error("Invalid argument 0, expected Boolean")
    end
    advance()
    state.active = on
  end
  r.getEnergyStored = function()
    advance()
    return math.floor(state.stored)
  end
  r.getEnergyCapacity = function() return CAPACITY end
  r.getEnergyProducedLastTick = get("produced")
  r.getNumberOfControlRods = function() return count end
  r.getControlRodLevel = function(i)
    return rods[rodIndex(i)]
  end
  r.setAllControlRodLevels = function(n)
    n = rodLevel(n)
    advance()
    for i = 0, count - 1 do
      rods[i] = n
    end
  end
  r.setControlRodLevel = function(i, n)
    i = rodIndex(i)
    n = rodLevel(n)
    advance()
    rods[i] = n
  end
  r.getFuelTemperature = get("heat")
  r.getCasingTemperature = function()
    advance()
    return 20 + (state.heat - 20) * 0.8
  end
  r.getFuelAmount = function()
    advance()
    return math.floor(state.fuel)
  end
  r.getFuelAmountMax = function() return 8000 end
  r.getWasteAmount = function()
    advance()
    return math.floor(state.waste)
  end
  r.getFuelConsumedLastTick = get("fuelUsed")

  -- Not on the real port: what the machines take.
  r.setLoad = function(load)
    advance()
    state.load = math.max(0, load)
  end
  r.getLoad = function() return state.load end
  return r
end

return sim
