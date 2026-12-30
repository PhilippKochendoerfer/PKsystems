-- reactor: regulate an Extreme Reactors reactor. See: man reactor
-- The regulation runs in the rc service reactord.

local shell = require("shell")
local reactor = require("pk.reactor")

local args, options = shell.parse(...)
local command = args[1] or "status"

local function fail(text)
  io.stderr:write("reactor: " .. text .. "\n")
  os.exit(1)
end

-- Whether reactord is enabled in /etc/rc.cfg.
local function enabled()
  local env = {}
  local chunk = loadfile("/etc/rc.cfg", "t", env)
  if chunk and pcall(chunk) then
    for _, name in ipairs(env.enabled or {}) do
      if name == "reactord" then
        return true
      end
    end
  end
  return false
end

local function save(config)
  local ok, why = reactor.writeConfig(config)
  if not ok then
    fail("cannot save " .. reactor.CONFIG .. ": " .. tostring(why))
  end
end

-- 1234567 -> "1,234,567"
local function number(n)
  local text = tostring(math.floor(n + 0.5))
  local sign, digits = text:match("^(-?)(%d+)$")
  if not digits then
    return text
  end
  return sign .. digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

local function percent(text, what)
  local n = tonumber(text)
  if not n or n < 0 or n > 100 then
    fail(what)
  end
  return reactor.clamp(n)
end

local function level(text)
  return percent(text, "a rod level is a number from 0 (out) to 100 (in)")
end

if command == "on" then
  local config = reactor.readConfig()
  config.sim = options.sim and true or nil
  if type(options.address) == "string" then
    config.address = options.address
  end
  save(config)
  if reactor.running then
    shell.execute("rc reactord stop") -- start reads the new settings
  end
  if not enabled() then
    shell.execute("rc reactord enable")
  end
  shell.execute("rc reactord start")
  command = "status"

elseif command == "off" then
  if reactor.running then
    shell.execute("rc reactord stop")
  end
  if enabled() then
    shell.execute("rc reactord disable")
  end
  print("The rods stay where they are.")
  command = "status"

elseif command == "auto" then
  local config = reactor.readConfig()
  config.mode = "auto"
  save(config)
  if reactor.running then
    reactor.running:setMode("auto")
    reactor.running:step()
  end
  command = "status"

elseif command == "target" then
  if not args[2] then
    fail("give a target: reactor target 0-100 (percent of the buffer)")
  end
  local n = percent(args[2], "a target is a number from 0 to 100, percent of the buffer")
  local config = reactor.readConfig()
  config.target = n
  save(config)
  if reactor.running then
    reactor.running:setTarget(n)
  end
  command = "status"

elseif command == "manual" then
  local c = reactor.running
  local n
  if args[2] then
    n = level(args[2])
  elseif c and c.status.rods then
    n = c.status.rods
  else
    fail("give a rod level: reactor manual 0-100")
  end
  local config = reactor.readConfig()
  config.mode, config.level = "manual", n
  save(config)
  if c then
    c:setMode("manual", n)
    c:step()
  end
  command = "status"

elseif command == "sim" then
  local c = reactor.running
  if not (c and c.sim) then
    fail("no simulated reactor runs (reactor on --sim)")
  end
  local load = tonumber(args[2])
  if args[2] and not load then
    fail("the load is a number, RF per tick")
  end
  if load then
    c.sim.setLoad(load)
  end
  print("Simulated machines take " .. number(c.sim.getLoad()) .. " RF/t")
  command = "status"

elseif command ~= "status" then
  fail("unknown command " .. command .. "; see: man reactor")
end

-- status
local c = reactor.running
print("Service:  " .. (c and "runs" or "does not run") .. ", "
  .. (enabled() and "starts at boot" or "does not start at boot"))
if not c then
  os.exit(0)
end
local s = c.status
local mode = c.mode == "manual" and ("manual, rods at " .. tostring(c.level) .. " %")
  or ("auto, keeps the buffer at " .. c.target .. " %")
print("Mode:     " .. mode .. (c.sim and " (simulated reactor)" or ""))
if s.error and not s.stored then
  print("Problem:  " .. s.error)
  os.exit(0)
end
print("Reactor:  " .. (s.active and "active" or "off"))
print(string.format("Buffer:   %s of %s RF (%d %%)", number(s.stored), number(s.capacity),
  math.floor(100 * s.stored / s.capacity + 0.5)))
print("Rods:     " .. s.rods .. " % in (" .. s.rodCount .. " rods)")
print("Produced: " .. number(s.produced) .. " RF/t"
  .. (s.used and ("   Used: " .. (s.full and "at most " or "") .. number(s.used) .. " RF/t") or ""))
if s.full then
  print("          the buffer is full: what is not used is lost")
end
if s.efficiency then
  print("Yield:    " .. number(s.efficiency) .. " RF per mB of fuel (last minute)")
end
print(string.format("Heat:     fuel %s °C, casing %s °C", number(s.fuelTemperature),
  number(s.casingTemperature)))
print(string.format("Fuel:     %s of %s mB, waste %s mB, %.3f mB/t", number(s.fuel),
  number(s.fuelMax), number(s.waste), s.fuelUsed))
if s.error then
  print("Problem:  " .. s.error)
end
