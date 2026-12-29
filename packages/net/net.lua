-- pk.net: the base of PKsystems network services (auth, dns, ...).
--
-- A service describes its protocol once:
--
--   local net = require("pk.net")
--   local proto = net.protocol({ tag = "pkauth", version = 1, port = 54 })
--
-- Every message is  tag, version, op, id, args...  A packet has at most
-- 8 parts (`maxNetworkPacketParts`, read in OpenComputers master-MC1.12,
-- application.conf), so a message has at most 4 args; parts are nil,
-- boolean, number or string only. One port per service: a tier 1
-- wireless card can open only one (`maxOpenPorts`).
--
-- Clients:   local client = net.client(proto, options)
--            client:server(at)          which server to use
--            client:request(at, op, ...) send and wait for the answer
-- Servers:   local service = net.serve(proto, handle)   handle(from, msg, now)
--            service:stop()
--
-- The sender address of a message is the address of the sending card,
-- set by the game; programs cannot choose it (read in OpenComputers
-- master-MC1.12, server/component/NetworkCard.scala). Services build on
-- that.

-- OpenOS modules, loaded on first use: the protocol part works without
-- them (e.g. server logic tested on the PC).
local lib = setmetatable({}, { __index = function(t, name)
  local module = require(name)
  rawset(t, name, module)
  return module
end })

local net = {}

net.MAX_ARGS = 4
net.TIMEOUT = 2

-- ----------------------------------------------------------- protocol

local Protocol = {}
Protocol.__index = Protocol

-- options: tag, version, port, timeout (seconds to wait for answers)
function net.protocol(options)
  assert(type(options.tag) == "string", "protocol needs a tag")
  assert(type(options.port) == "number", "protocol needs a port")
  return setmetatable({
    tag = options.tag,
    version = options.version or 1,
    port = options.port,
    timeout = options.timeout or net.TIMEOUT,
  }, Protocol)
end

-- The parts of a message, ready for modem.send / modem.broadcast.
function Protocol:encode(op, id, ...)
  local n = select("#", ...)
  if n > net.MAX_ARGS then
    error("message has " .. n .. " args, at most " .. net.MAX_ARGS, 2)
  end
  return self.tag, self.version, op, id, ...
end

-- Reads the data parts of a modem_message (those after the distance).
-- Returns { op = ..., id = ..., [1] = arg1, ..., n = #args }, or nil and
-- why, for anything that is not a message of this protocol.
function Protocol:decode(tag, version, op, id, ...)
  if tag ~= self.tag then
    return nil, "other protocol"
  end
  if version ~= self.version then
    return nil, "protocol version " .. tostring(version)
  end
  if type(op) ~= "string" or type(id) ~= "number" then
    return nil, "malformed"
  end
  local message = table.pack(...)
  message.op, message.id = op, id
  return message
end

-- A number that matches an answer to its request.
function net.newId()
  return math.random(1, 0x7FFFFFFF)
end

-- ----------------------------------------------------------- helpers

function net.modem()
  if lib.component.isAvailable("modem") then
    return lib.component.modem
  end
end

-- The address this computer sends from: its network card, or the
-- computer itself when there is none (then only a local server works).
function net.address()
  local m = net.modem()
  return m and m.address or lib.computer.address()
end

-- Runs fn with the port open, and closes it again if it was closed.
local function withPort(m, port, fn)
  local opened = false
  if not m.isOpen(port) then
    opened = m.open(port)
  end
  local results = table.pack(pcall(fn))
  if opened then
    m.close(port)
  end
  if not results[1] then
    error(results[2], 0)
  end
  return table.unpack(results, 2, results.n)
end

local function readTable(path)
  local file = path and io.open(path)
  if not file then
    return {}
  end
  local text = file:read("*a")
  file:close()
  return require("serialization").unserialize(text) or {}
end

-- A short form of a server for showing: "pksystems (3f2a9c1e)".
function net.describe(server)
  return (server.name or "?") .. " (" .. server.address:sub(1, 8)
    .. (server.here and ", this computer" or "") .. ")"
end

-- ----------------------------------------------------------- client

local Client = {}
Client.__index = Client

-- options:
--   config   path of a settings file with `server` (an address) and
--            `realm` (a server name), e.g. "/etc/pk/auth.cfg"
--   here     function returning the server running on this computer, or
--            nil; it has `name` and `handle(from, msg, now)`
-- A client keeps the servers it found until reboot, as OpenOS shares
-- loaded modules between programs (read in OpenOS 1.8.9, lib/package.lua).
function net.client(proto, options)
  options = options or {}
  return setmetatable({
    proto = proto,
    config = options.config,
    here = options.here or function() end,
    found = {}, -- server name (or "") -> { address = ..., name = ... }
  }, Client)
end

-- Every server that answers `where` within the timeout, as a list of
-- { address = ..., name = ... }. With a name, only servers of that name.
function Client:find(name)
  local m = net.modem()
  if not m then
    return {}
  end
  local proto = self.proto
  return withPort(m, proto.port, function()
    local id = net.newId()
    m.broadcast(proto.port, proto:encode("where", id, name))
    local servers, seen = {}, {}
    local deadline = lib.computer.uptime() + proto.timeout
    while true do
      local left = deadline - lib.computer.uptime()
      if left <= 0 then
        break
      end
      local signal, _, from, port, _, a, b, c, d, e, f, g, h = lib.event.pull(left, "modem_message")
      if signal and port == proto.port then
        local msg = proto:decode(a, b, c, d, e, f, g, h)
        if msg and msg.id == id and msg.op == "here" and not seen[from] then
          seen[from] = true
          servers[#servers + 1] = { address = from, name = msg[1] }
        end
      end
    end
    return servers
  end)
end

-- The server to use: { address = ..., name = ..., here = bool }, or nil
-- and why ("noserver"; "several" and the list of servers). `at` picks a
-- server by name. In order: the server on this computer (if its name
-- fits), `server` in the config, one found before, the only one that
-- answers (of name `at`, or `realm` in the config).
function Client:server(at)
  local config = readTable(self.config)
  at = at or config.realm
  local here = self.here()
  if here and (at == nil or at == here.name) then
    return { address = net.address(), name = here.name, here = true }
  end
  if config.server and (at == nil or at == config.realm) then
    return { address = config.server, name = config.realm }
  end
  local key = at or ""
  if self.found[key] then
    return self.found[key]
  end
  local servers = self:find(at)
  if #servers == 0 then
    return nil, "noserver"
  end
  if #servers > 1 then
    return nil, "several", servers
  end
  self.found[key] = servers[1]
  if servers[1].name then
    self.found[servers[1].name] = servers[1]
  end
  return servers[1]
end

-- Forget the servers found before, e.g. after one stopped answering.
function Client:forget()
  self.found = {}
end

-- Sends a request to the server `at` (nil: the default one) and returns
-- the answer as a list {op, args...} and the server, or nil and why
-- ("noserver", "several" and the list, "timeout", "no network card").
function Client:request(at, op, ...)
  local server, reason, servers = self:server(at)
  if not server then
    return nil, reason, servers
  end
  if server.here then
    local msg = table.pack(...)
    msg.op, msg.id = op, 0
    return self.here():handle(net.address(), msg, lib.computer.uptime()), server
  end
  local m = net.modem()
  if not m then
    return nil, "no network card"
  end
  local proto = self.proto
  local args = table.pack(...)
  local answer = withPort(m, proto.port, function()
    local id = net.newId()
    m.send(server.address, proto.port, proto:encode(op, id, table.unpack(args, 1, args.n)))
    local deadline = lib.computer.uptime() + proto.timeout
    while true do
      local left = deadline - lib.computer.uptime()
      if left <= 0 then
        return nil
      end
      local signal, _, from, port, _, a, b, c, d, e, f, g, h = lib.event.pull(left, "modem_message")
      if signal and from == server.address and port == proto.port then
        local msg = proto:decode(a, b, c, d, e, f, g, h)
        if msg and msg.id == id then
          local list = { msg.op }
          for i = 1, msg.n do
            list[i + 1] = msg[i]
          end
          return list
        end
      end
    end
  end)
  if not answer then
    self:forget()
    return nil, "timeout"
  end
  return answer, server
end

-- ----------------------------------------------------------- server

-- Answers messages of proto on every network card of this lib.computer.
-- handle(from, msg, now) returns the answer as a list {op, args...}, or
-- nil for no answer. It runs inside whichever program pulls signals
-- (read in OpenOS 1.8.9, lib/lib.event.lua), so it must not block.
-- Returns an object with stop().
function net.serve(proto, handle)
  local listener = function(_, receiver, from, port, _, ...)
    if port ~= proto.port then
      return
    end
    local msg = proto:decode(...)
    if not msg then
      return
    end
    local answer = handle(from, msg, lib.computer.uptime())
    if answer then
      lib.component.invoke(receiver, "send", from, proto.port,
        proto:encode(answer[1], msg.id, table.unpack(answer, 2, 1 + net.MAX_ARGS)))
    end
  end
  lib.event.listen("modem_message", listener)
  local opened = {}
  for address in lib.component.list("modem") do
    if not lib.component.invoke(address, "isOpen", proto.port) then
      lib.component.invoke(address, "open", proto.port)
      opened[#opened + 1] = address
    end
  end
  return {
    stop = function()
      lib.event.ignore("modem_message", listener)
      for _, address in ipairs(opened) do
        pcall(lib.component.invoke, address, "close", proto.port)
      end
    end,
  }
end

return net
