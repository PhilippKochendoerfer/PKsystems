-- pk.reactor.sim: a simulated passively cooled reactor, for tests where
-- Extreme Reactors is not installed (Ocelot, the PC).
--
--   local sim = require("pk.reactor.sim")
--   local r = sim.new()        -- the same calls as component br_reactor
--   r.setLoad(800)             -- what the machines take, RF per tick
--
-- Only the calls pk.reactor uses, and they behave as on the real port
-- (read in ExtremeReactors 1.12.2-0.4.5.68 with ZeroCore 1.12.2-0.1.2.9
-- and OpenComputers master-MC1.12; see pk.reactor): numbers must be
-- floats (in Lua 5.3: 0.0, not 0); a failing call returns nil and a
-- message; calls that set something act a tick later, and their errors
-- go to r.serverLog instead of the program. The physics
-- is made up and much simpler: heat follows the rods with a delay, the
-- output follows the heat. Only the heat brake is the mod's own formula
-- (RadiationHelper.radiate): hot fuel makes less heat from the same
-- fuel, so a cooler reactor gets more RF out of each mB.

local sim = {}

local CAPACITY = 10000000 -- RF, as the real buffer
local HEAT = 4000         -- degrees above 20 with all rods out, before the brake
local RF_PER_DEGREE = 0.94 -- RF per tick and degree above 20: ~2000 at full power
local FUEL = 0.05         -- mB per tick with all rods out
local DELAY = 10          -- seconds until heat has moved about two thirds

-- The heat brake of the mod: 1 when cold, about 0.6 at 2000 degrees.
local function brake(heat)
  return 1 - 0.95 * math.exp(-10 * math.exp(-0.0012 * heat))
end

-- options.clock: seconds (default computer.uptime); options.load: RF per
-- tick taken by the machines (default 600); options.stored: RF at start;
-- options.size: a bigger reactor, as many times the RF and fuel (default 1).
function sim.new(options)
  options = options or {}
  local clock = options.clock or require("computer").uptime
  local size = options.size or 1
  local state = {
    active = true,
    rods = 100,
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
      local power = state.active and (100 - state.rods) / 100 or 0
      local goal = 20 + HEAT * power * brake(state.heat)
      state.heat = state.heat + (goal - state.heat) * math.min(1, dt / DELAY)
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

  -- ZeroCore takes only a Java Double, which OpenComputers makes of a
  -- Lua float; an integer comes as a Long (Lua 5.3). Lua 5.2 has no
  -- integers, so there any number passes here (not checked on the port).
  local function isDouble(x)
    if type(x) ~= "number" then return false end
    return not math.type or math.type(x) == "float"
  end

  -- What a failing call gives: nil and the message, wrapped by ZeroCore.
  local function failed(class, text)
    return nil, "java.lang." .. class .. ": " .. text
  end

  local r = { type = "br_reactor", address = "simulated", simulated = true }
  r.serverLog = {} -- errors of calls that set something

  -- Calls that set something: checked and done on the next server tick.
  local pending = {}
  local function later(fn)
    pending[#pending + 1] = { due = clock() + 0.05, fn = fn }
  end
  local realAdvance = advance
  advance = function()
    local now = clock()
    local left = {}
    for _, p in ipairs(pending) do
      if now >= p.due then
        realAdvance() -- up to now, then act
        local ok, why = pcall(p.fn)
        if not ok then r.serverLog[#r.serverLog + 1] = tostring(why) end
      else
        left[#left + 1] = p
      end
    end
    pending = left
    realAdvance()
  end

  local function level(n)
    if not isDouble(n) then error("Invalid argument 0, expected Number", 0) end
    n = math.floor(n + 0.5)
    if n < 0 or n > 100 then error("Invalid argument 0, valid range is 0 : 100", 0) end
    return n
  end
  r.getConnected = function() return true end
  r.getMultiblockAssembled = function() return true end
  r.isActivelyCooled = function() return false end
  r.getActive = get("active")
  r.setActive = function(...)
    if select("#", ...) < 1 then
      return failed("IllegalArgumentException", "Insufficient number of arguments, expected 1")
    end
    local on = ...
    later(function()
      if type(on) ~= "boolean" then error("Invalid argument 0, expected Boolean", 0) end
      state.active = on
    end)
  end
  r.getEnergyStored = function()
    advance()
    return math.floor(state.stored)
  end
  r.getEnergyCapacity = function() return CAPACITY end
  r.getEnergyProducedLastTick = get("produced")
  r.getNumberOfControlRods = function() return 4 end
  r.getControlRodLevel = function(...)
    if select("#", ...) < 1 then
      return failed("IllegalArgumentException", "Insufficient number of arguments, expected 1")
    end
    local i = ...
    if not isDouble(i) then
      return failed("IllegalArgumentException", "Invalid argument 0, expected Number")
    end
    i = math.floor(i + 0.5)
    if i < 0 or i >= 4 then
      return failed("IndexOutOfBoundsException",
        string.format("Invalid argument %d, control rod index is out of bounds", i))
    end
    advance()
    return state.rods
  end
  r.setAllControlRodLevels = function(...)
    if select("#", ...) < 1 then
      return failed("IllegalArgumentException", "Insufficient number of arguments, expected 1")
    end
    local n = ...
    later(function() state.rods = level(n) end)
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
