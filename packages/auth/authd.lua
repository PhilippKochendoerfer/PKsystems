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
local computer = require("computer")
local event = require("event")
local filesystem = require("filesystem")
local serialization = require("serialization")

local protocol = require("pk.auth.protocol")
local server = require("pk.auth.server")
local sha256 = require("pk.auth.sha256")

local DATA = "/etc/pk/auth/accounts.cfg"
local CONFIG = "/etc/pk/auth.cfg"

local listener, opened = nil, {}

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
  if listener then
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

  listener = function(_, receiver, from, port, _, ...)
    if port ~= protocol.PORT then
      return
    end
    local msg = protocol.decode(...)
    if not msg then
      return
    end
    local answer = s:handle(from, msg, computer.uptime())
    if answer then
      component.invoke(receiver, "send", from, protocol.PORT,
        protocol.encode(answer[1], msg.id, table.unpack(answer, 2, 1 + protocol.MAX_ARGS)))
    end
  end
  event.listen("modem_message", listener)

  -- Listen on every network card of this computer.
  opened = {}
  for address in component.list("modem") do
    if not component.invoke(address, "isOpen", protocol.PORT) then
      component.invoke(address, "open", protocol.PORT)
      opened[#opened + 1] = address
    end
  end
  server.running = s
end

function stop()
  if not listener then
    return
  end
  event.ignore("modem_message", listener)
  listener = nil
  for _, address in ipairs(opened) do
    pcall(component.invoke, address, "close", protocol.PORT)
  end
  opened = {}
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
