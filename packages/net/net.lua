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
--            client:requestAsync(at, callback, op, ...)
--                                       send, and call back with the answer;
--                                       does not wait (for services, ui apps)
-- Servers:   local service = net.serve(proto, handle)
--              handle(from, msg, now, reply): return the answer, or
--              return nil and call reply(answer) later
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

-- options: tag, version, port, timeout (seconds to wait for servers to
-- answer `where`), wait (seconds to wait for the answer to a request;
-- default timeout; longer when the server itself must ask another one)
function net.protocol(options)
  assert(type(options.tag) == "string", "protocol needs a tag")
  assert(type(options.port) == "number", "protocol needs a port")
  return setmetatable({
    tag = options.tag,
    version = options.version or 1,
    port = options.port,
    timeout = options.timeout or net.TIMEOUT,
    wait = options.wait or options.timeout or net.TIMEOUT,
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

local function writeTable(path, data)
  lib.filesystem.makeDirectory(lib.filesystem.path(path))
  local file = assert(io.open(path, "w"))
  file:write(require("serialization").serialize(data))
  file:close()
end

-- A short form of a server for showing: "pksystems (3f2a9c1e)".
function net.describe(server)
  return (server.name or "?") .. " (" .. server.address:sub(1, 8)
    .. (server.here and ", this computer" or "") .. ")"
end

-- ----------------------------------------------------------- client

-- A decoded message as an answer list {op, args...}.
local function answerOf(msg)
  local list = { msg.op }
  for i = 1, msg.n do
    list[i + 1] = msg[i]
  end
  return list
end

local Client = {}
Client.__index = Client

-- options:
--   config   path of a settings file with `server` (an address) and
--            `realm` (a server name), e.g. "/etc/pk/auth.cfg"
--   here     function returning the server running on this computer, or
--            nil; it has `name` and `handle(from, msg, now)`
--   pin      true: use a server found by broadcast only once it is
--            trusted, i.e. its address is kept under its name in
--            `trusted` in the config (client:trust); a trusted name that
--            answers from another address is refused ("changed"). The
--            sender address cannot be faked, so after this first
--            contact nothing can pose as the server (#45).
-- A client keeps the servers it found until reboot, as OpenOS shares
-- loaded modules between programs (read in OpenOS 1.8.9, lib/package.lua).
function net.client(proto, options)
  options = options or {}
  return setmetatable({
    proto = proto,
    config = options.config,
    here = options.here or function() end,
    pin = options.pin == true,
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
  local server, key, name = self:known(at)
  if server then
    return server
  end
  return self:choose(key, self:find(name))
end

-- The server to use when it is known without asking the network; else
-- nil, the key it would be kept under, and the name to look for.
function Client:known(at)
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
  return self.found[key], key, at
end

-- Picks the only server of those that answered, and keeps it. With pin:
-- a trusted one first; refuses "changed" (a trusted name from another
-- address) and "untrusted" (a first contact), with the servers.
function Client:choose(key, servers)
  if self.pin then
    local trusted = readTable(self.config).trusted or {}
    local good = {}
    for _, s in ipairs(servers) do
      if s.name and trusted[s.name] == s.address then
        good[#good + 1] = s
      end
    end
    if #good == 1 then
      servers = good
    else
      for _, s in ipairs(servers) do
        if s.name and trusted[s.name] and trusted[s.name] ~= s.address then
          s.trusted = trusted[s.name]
          return nil, "changed", { s }
        end
      end
      if #servers == 1 and not (servers[1].name and trusted[servers[1].name]) then
        return nil, "untrusted", servers
      end
    end
  end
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

-- Trusts `address` as the server named `name` from now on (pin), kept
-- in the config; address nil: no longer.
function Client:trust(name, address)
  local config = readTable(self.config)
  config.trusted = config.trusted or {}
  config.trusted[name] = address
  writeTable(self.config, config)
  self:forget()
end

-- The trusted servers: name -> address.
function Client:trusted()
  return readTable(self.config).trusted or {}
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
    -- A local server may answer later (when it asks another server
    -- first); the signals pulled meanwhile still reach every listener.
    local late
    local msg = table.pack(...)
    msg.op, msg.id = op, 0
    local answer = self.here():handle(net.address(), msg, lib.computer.uptime(),
      function(a) late = a end)
    local deadline = lib.computer.uptime() + self.proto.wait
    while not (answer or late) and lib.computer.uptime() < deadline do
      lib.event.pull(deadline - lib.computer.uptime())
    end
    if not (answer or late) then
      return nil, "timeout"
    end
    return answer or late, server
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
    local deadline = lib.computer.uptime() + proto.wait
    while true do
      local left = deadline - lib.computer.uptime()
      if left <= 0 then
        return nil
      end
      local signal, _, from, port, _, a, b, c, d, e, f, g, h = lib.event.pull(left, "modem_message")
      if signal and from == server.address and port == proto.port then
        local msg = proto:decode(a, b, c, d, e, f, g, h)
        if msg and msg.id == id then
          return answerOf(msg)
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

-- ----------------------------------------------------------- without waiting
--
-- The same requests, for programs that must not wait: a service that
-- asks another service, or a ui app. One listener and the port stay
-- open while something is waiting; a timer ends each wait (event.timer,
-- event.cancel: read in OpenOS 1.8.9, lib/core/full_event.lua).

local function openWait(self)
  local w = self.waiting
  if w then
    w.count = w.count + 1
    return w
  end
  local m = net.modem()
  if not m then
    return nil
  end
  local proto = self.proto
  w = { count = 1, modem = m, pending = {} }
  if not m.isOpen(proto.port) then
    w.opened = m.open(proto.port)
  end
  w.listener = function(_, _, from, port, _, ...)
    if port ~= proto.port then
      return
    end
    local msg = proto:decode(...)
    local onAnswer = msg and w.pending[msg.id]
    if onAnswer then
      onAnswer(from, msg)
    end
  end
  lib.event.listen("modem_message", w.listener)
  self.waiting = w
  return w
end

local function closeWait(self, w)
  w.count = w.count - 1
  if w.count == 0 then
    lib.event.ignore("modem_message", w.listener)
    if w.opened then
      pcall(w.modem.close, self.proto.port)
    end
    self.waiting = nil
  end
end

-- Sends op to `address` (nil: a broadcast) and calls onAnswer(from, msg)
-- for every answer to it, until onAnswer returns true or `seconds` pass;
-- then onEnd(why), why = "no network card" or nil.
local function ask(self, address, seconds, op, args, onAnswer, onEnd)
  local w = openWait(self)
  if not w then
    return onEnd("no network card")
  end
  local id = net.newId()
  local timer
  local done = false
  local function finish()
    if done then
      return
    end
    done = true
    w.pending[id] = nil
    if timer then
      lib.event.cancel(timer)
    end
    closeWait(self, w)
    onEnd()
  end
  w.pending[id] = function(from, msg)
    if onAnswer(from, msg) then
      finish()
    end
  end
  timer = lib.event.timer(seconds, finish)
  local parts = table.pack(self.proto:encode(op, id, table.unpack(args, 1, args.n)))
  if address then
    w.modem.send(address, self.proto.port, table.unpack(parts, 1, parts.n))
  else
    w.modem.broadcast(self.proto.port, table.unpack(parts, 1, parts.n))
  end
end

-- As find, but calls callback(servers) instead of returning them.
function Client:findAsync(name, callback)
  local servers, seen = {}, {}
  ask(self, nil, self.proto.timeout, "where", table.pack(name), function(from, msg)
    if msg.op == "here" and not seen[from] then
      seen[from] = true
      servers[#servers + 1] = { address = from, name = msg[1] }
    end
  end, function()
    callback(servers)
  end)
end

-- As server, but calls callback(server) or callback(nil, why, servers).
function Client:serverAsync(at, callback)
  local server, key, name = self:known(at)
  if server then
    return callback(server)
  end
  self:findAsync(name, function(servers)
    callback(self:choose(key, servers))
  end)
end

-- As request, but returns at once and later calls callback(answer,
-- server), or callback(nil, why[, servers]).
function Client:requestAsync(at, callback, op, ...)
  local args = table.pack(...)
  self:serverAsync(at, function(server, reason, servers)
    if not server then
      return callback(nil, reason, servers)
    end
    if server.here then
      local replied = false
      local function reply(answer)
        if not replied then
          replied = true
          callback(answer, server)
        end
      end
      local msg = table.pack(table.unpack(args, 1, args.n))
      msg.op, msg.id = op, 0
      local answer = self.here():handle(net.address(), msg, lib.computer.uptime(), reply)
      if answer then
        reply(answer)
      end
      return
    end
    local got
    ask(self, server.address, self.proto.wait, op, args, function(from, msg)
      if from == server.address then
        got = answerOf(msg)
        return true
      end
    end, function(why)
      if got then
        return callback(got, server)
      end
      self:forget()
      callback(nil, why or "timeout")
    end)
  end)
end

-- ----------------------------------------------------------- server

-- Answers messages of proto on every network card of this computer.
-- handle(from, msg, now, reply) returns the answer as a list {op,
-- args...}, or nil: then no answer, or one given later with
-- reply(answer). It runs inside whichever program pulls signals (read
-- in OpenOS 1.8.9, lib/event.lua), so it must not block: to ask another
-- server first, use requestAsync and reply when it calls back.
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
    local replied = false
    local function reply(answer)
      if replied or not answer then
        return
      end
      replied = true
      pcall(lib.component.invoke, receiver, "send", from, proto.port,
        proto:encode(answer[1], msg.id, table.unpack(answer, 2, 1 + net.MAX_ARGS)))
    end
    reply(handle(from, msg, lib.computer.uptime(), reply))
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
