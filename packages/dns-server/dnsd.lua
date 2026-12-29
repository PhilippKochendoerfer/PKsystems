-- dnsd: the dns server as an OpenOS rc service.
--
--   rc dnsd start | stop | status        (or: dns-server on | off)
--
-- OpenOS loads this file from /etc/rc.d/ and calls its global functions
-- (read in OpenOS 1.8.9, bin/rc.lua). start must not block: it only
-- registers a listener, which then runs inside whichever program pulls
-- signals (lib/event.lua). To know who sends register or remove, it asks
-- the auth server without waiting (pk.auth.whoAsync) and answers when
-- that answer comes.
--
-- Settings in /etc/pk/dns.cfg: name = "pksystems" (the server's name),
-- auth = "NAME" (the auth server it trusts; nil: the only one that
-- answers), admins = { "ACCOUNT", ... } (may change every name). Names
-- are kept in /etc/pk/dns/names.cfg.
--
-- The card needs two ports open, 53 (dns) and 54 (answers of the auth
-- server), unless the auth server runs on this computer: a tier 1
-- wireless card can open only one (read in OpenComputers master-MC1.12,
-- application.conf `maxOpenPorts`).

local event = require("event")
local filesystem = require("filesystem")
local serialization = require("serialization")

local net = require("pk.net")
local auth = require("pk.auth")
local protocol = require("pk.dns.protocol")
local server = require("pk.dns.server")

local DATA = "/etc/pk/dns/names.cfg"
local CONFIG = "/etc/pk/dns.cfg"

local service = nil

local function readTable(path)
  local file = io.open(path)
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return serialization.unserialize(text)
end

local function save(data)
  filesystem.makeDirectory(filesystem.path(DATA))
  local file, reason = io.open(DATA, "w")
  if not file then
    event.onError("dnsd: cannot save names: " .. tostring(reason))
    return
  end
  file:write(serialization.serialize(data))
  file:close()
end

function start()
  if service then
    io.stderr:write("dnsd is running already\n")
    return
  end
  local config = readTable(CONFIG) or {}
  local s = server.new({
    name = config.name,
    auth = config.auth,
    admins = config.admins,
    data = readTable(DATA),
    save = save,
    who = function(address, callback)
      auth.whoAsync(address, config.auth, callback)
    end,
  })
  service = net.serve(protocol, function(from, msg, now, reply)
    return s:handle(from, msg, now, reply)
  end)
  server.running = s
end

function stop()
  if not service then
    return
  end
  service.stop()
  service = nil
  server.running = nil
end

function status()
  local s = server.running
  if s then
    print("dnsd runs as \"" .. s.name .. "\", " .. #s:list() .. " names, auth "
      .. (s.auth or "(the only one)"))
  else
    print("dnsd is not running")
  end
end
