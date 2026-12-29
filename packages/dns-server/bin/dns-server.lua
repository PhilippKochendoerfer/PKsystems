-- dns-server: run and manage the dns server on this computer.
-- See: man dns-server
--
-- Not security (D6). The admin can read and change everything.

local shell = require("shell")
local dns = require("pk.dns")
local server = require("pk.dns.server")

local args, options = shell.parse(...)
local command = args[1]

local function fail(text)
  io.stderr:write("dns-server: " .. text .. "\n")
  os.exit(1)
end

-- Whether dnsd is enabled in /etc/rc.cfg.
local function enabled()
  local env = {}
  local chunk = loadfile("/etc/rc.cfg", "t", env)
  if chunk and pcall(chunk) then
    for _, name in ipairs(env.enabled or {}) do
      if name == "dnsd" then
        return true
      end
    end
  end
  return false
end

local function running()
  local s = server.running
  if not s then
    fail("the dns server does not run here (dns-server on)")
  end
  return s
end

-- Keeps settings in /etc/pk/dns.cfg with the other ones.
local function setConfig(key, value)
  if not (value:match("^[a-z][a-z0-9%-]*$") and #value <= 32) then
    fail("names use a-z, 0-9 and -, start with a letter, at most 32 characters")
  end
  local serialization = require("serialization")
  local filesystem = require("filesystem")
  local config = {}
  local file = io.open(dns.CONFIG)
  if file then
    config = serialization.unserialize(file:read("*a")) or {}
    file:close()
  end
  config[key] = value
  filesystem.makeDirectory(filesystem.path(dns.CONFIG))
  file = assert(io.open(dns.CONFIG, "w"))
  file:write(serialization.serialize(config))
  file:close()
end

if command == "on" then
  local changed = false
  for _, key in ipairs({ "name", "auth" }) do
    if type(options[key]) == "string" then
      setConfig(key, options[key])
      changed = true
    end
  end
  if changed and server.running then
    shell.execute("rc dnsd stop") -- start reads the new settings
  end
  if not enabled() then
    shell.execute("rc dnsd enable")
  end
  if not server.running then
    shell.execute("rc dnsd start")
  end
  command = "status"

elseif command == "off" then
  if server.running then
    shell.execute("rc dnsd stop")
  end
  if enabled() then
    shell.execute("rc dnsd disable")
  end
  command = "status"
end

if command == "status" then
  local s = server.running
  print((s and ("runs as \"" .. s.name .. "\", " .. #s:list() .. " names, auth server "
    .. (s.auth or "(the only one)")) or "not running")
    .. "; " .. (enabled() and "starts at boot" or "does not start at boot"))

elseif command == "list" then
  local s = running()
  for _, name in ipairs(s:list(args[2])) do
    local entry = s.data.names[name]
    print(string.format("%-24s %s  %s", name, entry.address, entry.owner))
  end

elseif command == "remove" then
  local s = running()
  if not args[2] then
    fail("remove NAME")
  end
  local ok, reason = s:remove(args[2])
  if not ok then
    fail(dns.explain(reason))
  end
  print("Removed " .. ok .. ".")

elseif command ~= "on" and command ~= "off" then
  print("Usage: dns-server on [--name=NAME] [--auth=NAME]")
  print("                         run the dns server here, now and at boot;")
  print("                         --auth: the auth server it trusts")
  print("       dns-server off    stop it, and not at boot")
  print("       dns-server status")
  print("       dns-server list [ACCOUNT]")
  print("       dns-server remove NAME")
  print("See: man dns-server")
end
