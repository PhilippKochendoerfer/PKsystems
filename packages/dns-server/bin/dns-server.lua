-- dns-server: run and manage the dns server on this computer.
-- See: man dns-server
--
-- Not security (D6). The admin can read and change everything.

local shell = require("shell")
local auth = require("pk.auth")
local accounts = require("pk.auth.protocol")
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

-- The settings in /etc/pk/dns.cfg, and writing them back.
local function readConfig()
  local file = io.open(dns.CONFIG)
  if not file then
    return {}
  end
  local config = require("serialization").unserialize(file:read("*a")) or {}
  file:close()
  return config
end

local function writeConfig(config)
  local filesystem = require("filesystem")
  filesystem.makeDirectory(filesystem.path(dns.CONFIG))
  local file = assert(io.open(dns.CONFIG, "w"))
  file:write(require("serialization").serialize(config))
  file:close()
end

local function setConfig(key, value)
  local stored, why = dns.normalize(value)
  if not stored then
    fail(why)
  end
  local config = readConfig()
  config[key] = stored
  writeConfig(config)
end

-- An account name in its stored form; warns when the auth server does
-- not know it, but goes on (a typo is fixed by running the command again).
local function account(name)
  local stored, why = accounts.normalize(name)
  if not stored then
    fail(why)
  end
  local at = readConfig().auth
  local found, reason = auth.exists(stored, at)
  if not found then
    if reason == "unknown" then
      print("warning: no account \"" .. stored .. "\" at " .. (at or "the auth server") .. " (added anyway)")
    else
      print("warning: " .. (at or "the auth server") .. " does not answer, account not checked")
    end
  end
  return stored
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
  -- The server's own name, with this computer's card, if it is free.
  local s = server.running
  local owner = type(options.owner) == "string" and account(options.owner) or nil
  if s and type(options.name) == "string" then
    local entry = s:lookup(s.name)
    if not entry or not entry.address then
      s:add(s.name, dns.address(), owner)
      print(s.name .. " -> " .. dns.address() .. "  (" .. (s:owner(s.name) or "no owner") .. ")")
    elseif entry.address ~= dns.address() then
      print("warning: " .. s.name .. " is " .. entry.address .. ", not this computer; left as it is")
    end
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
    print(string.format("%-24s %-36s  %s", name, entry.address or "(no address)", s:owner(name) or "-"))
  end

elseif command == "add" then
  local s = running()
  if not args[2] then
    fail("add NAME [ADDRESS] [--owner=ACCOUNT]")
  end
  local owner = type(options.owner) == "string" and account(options.owner) or nil
  local name, reason = s:add(args[2], args[3] or dns.address(), owner)
  if not name then
    fail(dns.explain(reason))
  end
  print(name .. " -> " .. s.data.names[name].address .. "  (" .. (s:owner(name) or "no owner") .. ")")

elseif command == "owner" then
  local s = running()
  if not args[2] then
    fail("owner DOMAIN [ACCOUNT]")
  end
  if args[3] then
    local name, reason = s:setOwner(args[2], account(args[3]))
    if not name then
      fail(dns.explain(reason))
    end
  end
  local entry = s:lookup(args[2])
  if not entry then
    fail(dns.explain("unknown"))
  end
  local stored = dns.normalize(args[2])
  print(stored .. "  owner " .. (s:owner(stored) or "none")
    .. (entry.address and "" or "  (no address)"))

elseif command == "admin" then
  local config = readConfig()
  local admins = config.admins or {}
  local action, who = args[2], args[3]
  if (action == "add" or action == "remove") and who then
    local name = action == "add" and account(who) or (accounts.normalize(who) or who)
    local kept = {}
    for _, a in ipairs(admins) do
      if a ~= name then
        kept[#kept + 1] = a
      end
    end
    if action == "add" then
      kept[#kept + 1] = name
    end
    table.sort(kept)
    admins = kept
    config.admins = admins
    writeConfig(config)
    if server.running then
      server.running:setAdmins(admins) -- at once, no restart
    end
  elseif action then
    fail("admin [add|remove ACCOUNT]")
  end
  print("Admins: " .. (#admins > 0 and table.concat(admins, ", ") or "none (only this computer)"))

elseif command == "remove" then
  local s = running()
  if not args[2] then
    fail("remove NAME")
  end
  local ok, reason = s:remove(args[2])
  if not ok then
    fail(dns.explain(reason))
  end
  print("Removed " .. ok .. (reason > 1 and (" and " .. (reason - 1) .. " names below it") or "") .. ".")

elseif command ~= "on" and command ~= "off" then
  print("Usage: dns-server on [--name=NAME] [--auth=NAME] [--owner=ACCOUNT]")
  print("                         run the dns server here, now and at boot;")
  print("                         --name also enters NAME for this computer,")
  print("                         its domain owned by --owner; --auth: the auth")
  print("                         server it trusts")
  print("       dns-server off    stop it, and not at boot")
  print("       dns-server status")
  print("       dns-server list [ACCOUNT]")
  print("       dns-server add NAME [ADDRESS] [--owner=ACCOUNT]")
  print("                         no login, no rules; ADDRESS: this computer")
  print("       dns-server owner DOMAIN [ACCOUNT]")
  print("                         who owns a domain; a new one gets no address")
  print("       dns-server remove NAME")
  print("       dns-server admin [add|remove ACCOUNT]")
  print("                         accounts that may change every name remotely")
  print("See: man dns-server")
end
