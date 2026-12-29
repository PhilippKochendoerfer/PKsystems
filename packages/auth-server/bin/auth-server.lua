-- auth-server: run and manage the auth server on this computer.
-- See: man auth-server
--
-- Not security (D6). The admin can read and change everything.

local shell = require("shell")
local auth = require("pk.auth")
local server = require("pk.auth.server")

local args, options = shell.parse(...)
local command = args[1]

local function fail(text)
  io.stderr:write("auth-server: " .. text .. "\n")
  os.exit(1)
end

-- Whether authd is enabled in /etc/rc.cfg.
local function enabled()
  local env = {}
  local chunk = loadfile("/etc/rc.cfg", "t", env)
  if chunk and pcall(chunk) then
    for _, name in ipairs(env.enabled or {}) do
      if name == "authd" then
        return true
      end
    end
  end
  return false
end

local function running()
  local s = server.running
  if not s then
    fail("the auth server does not run here (auth-server on)")
  end
  return s
end

-- Keeps the server's name in /etc/pk/auth.cfg with the other settings.
local function setName(name)
  -- The same form as dns names, e.g. auth.pk: parts of a-z, 0-9 and -
  -- that start with a letter, between dots; at most 64 characters.
  name = name:lower()
  local good = #name <= 64
  for part in (name .. "."):gmatch("(.-)%.") do
    good = good and part:match("^[a-z][a-z0-9%-]*$") ~= nil
  end
  if not good then
    fail("names are like auth.pk: parts of a-z, 0-9 and -, starting with a letter")
  end
  local serialization = require("serialization")
  local filesystem = require("filesystem")
  local config = {}
  local file = io.open(auth.CONFIG)
  if file then
    config = serialization.unserialize(file:read("*a")) or {}
    file:close()
  end
  config.name = name
  filesystem.makeDirectory(filesystem.path(auth.CONFIG))
  file = assert(io.open(auth.CONFIG, "w"))
  file:write(serialization.serialize(config))
  file:close()
end

if command == "on" then
  if type(options.name) == "string" then
    setName(options.name)
    if server.running then
      shell.execute("rc authd stop") -- start reads the new name
    end
  end
  if not enabled() then
    shell.execute("rc authd enable")
  end
  if not server.running then
    shell.execute("rc authd start")
  end
  command = "status"

elseif command == "off" then
  if server.running then
    shell.execute("rc authd stop")
  end
  if enabled() then
    shell.execute("rc authd disable")
  end
  command = "status"
end

if command == "status" then
  local s = server.running
  print((s and ("runs as \"" .. s.name .. "\", " .. #s:list() .. " accounts") or "not running")
    .. "; " .. (enabled() and "starts at boot" or "does not start at boot"))

elseif command == "list" then
  local s = running()
  for _, name in ipairs(s:list()) do
    local account = s.data.accounts[name]
    local count = 0
    for _ in pairs(account.addresses) do
      count = count + 1
    end
    print(string.format("%-16s %d trusted computer%s%s", name, count,
      count == 1 and "" or "s", account.checked and "" or ", not checked"))
  end

elseif command == "remove" or command == "reset" then
  local s = running()
  if not args[2] then
    fail(command .. " ACCOUNT")
  end
  local ok, reason
  if command == "remove" then
    ok, reason = s:remove(args[2])
  else
    local password, why = auth.readNewPassword()
    if not password then
      fail(why)
    end
    ok, reason = s:reset(args[2], password)
  end
  if not ok then
    fail(auth.explain(reason))
  end
  print(command == "remove" and "Removed." or "New password set.")

elseif command ~= "on" and command ~= "off" then
  print("Usage: auth-server on [--name=NAME]  run the auth server here, now and at boot")
  print("       auth-server off               stop it, and not at boot")
  print("       auth-server status")
  print("       auth-server list              the accounts")
  print("       auth-server remove ACCOUNT")
  print("       auth-server reset ACCOUNT     set a new password")
  print("See: man auth-server")
end
