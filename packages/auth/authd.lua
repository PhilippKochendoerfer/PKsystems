-- authd: the auth server as an OpenOS rc service.
--
--   rc authd start | stop | status        (or: auth serve on | off)
--
-- OpenOS loads this file from /etc/rc.d/ and calls its global functions
-- (read in OpenOS 1.8.9, bin/rc.lua). start must not block: it only
-- registers a listener, which then runs inside whichever program pulls
-- signals (lib/event.lua). Local values stay between calls, as rc keeps
-- the loaded file (lib/rc.lua).
--
-- Settings in /etc/pk/auth.cfg: name = "pksystems" (the server's name),
-- create = "onsite" (accounts only on this computer). Accounts are kept
-- in /etc/pk/auth/accounts.cfg.

local component = require("component")
local event = require("event")
local filesystem = require("filesystem")
local serialization = require("serialization")

local net = require("pk.net")
local protocol = require("pk.auth.protocol")
local server = require("pk.auth.server")
local sha256 = require("pk.auth.sha256")

local DATA = "/etc/pk/auth/accounts.cfg"
local CONFIG = "/etc/pk/auth.cfg"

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
    event.onError("authd: cannot save accounts: " .. tostring(reason))
    return
  end
  file:write(serialization.serialize(data))
  file:close()
end

-- n random bytes: the data card from tier 2 on (read in OpenComputers
-- master-MC1.12, server/component/DataCard.scala), else math.random.
local function random(n)
  if component.isAvailable("data") then
    local ok, bytes = pcall(component.data.random, n)
    if ok and bytes then
      return bytes
    end
  end
  local bytes = {}
  for i = 1, n do
    bytes[i] = string.char(math.random(0, 255))
  end
  return table.concat(bytes)
end

function start()
  if service then
    io.stderr:write("authd is running already\n")
    return
  end
  local config = readTable(CONFIG) or {}
  local s = server.new({
    name = config.name,
    create = config.create,
    data = readTable(DATA),
    random = random,
    hash = sha256.hex,
    save = save,
  })

  service = net.serve(protocol, function(from, msg, now)
    return s:handle(from, msg, now)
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
    print("authd runs as \"" .. s.name .. "\", " .. #s:list() .. " accounts")
  else
    print("authd is not running")
  end
end
