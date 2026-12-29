-- Tests of pk.net with a small imitation of network cards: one client,
-- servers, and a bus that delivers messages with the sender's address,
-- as OpenComputers does. Not imitated: distance, relays, lost packets.
-- Run on the PC: python tools/net/net.py net

local CLIENT = "c0000000-0000-4000-8000-000000000001"

local clock = 0
local queue = {}      -- signals for the client
local servers = {}    -- address -> { listener = fn, open = {port = true} }
local current         -- the server being set up by net.serve
local clientOpen = {}

local function deliver(address, from, port, ...)
  local s = servers[address]
  if s and s.open[port] and s.listener and not s.mute then
    s.listener("modem_message", address, from, port, 0, ...)
  end
end

provide("computer", {
  uptime = function() return clock end,
  address = function() return "computer" end,
})

provide("component", {
  isAvailable = function(kind) return kind == "modem" end,
  modem = {
    address = CLIENT,
    isOpen = function(port) return clientOpen[port] == true end,
    open = function(port) clientOpen[port] = true; return true end,
    close = function(port) clientOpen[port] = nil; return true end,
    send = function(address, port, ...) deliver(address, CLIENT, port, ...) end,
    broadcast = function(port, ...)
      for address in pairs(servers) do deliver(address, CLIENT, port, ...) end
    end,
  },
  list = function()
    local done = false
    return function()
      if not done then done = true; return current end
    end
  end,
  invoke = function(address, method, to, port, ...)
    local s = servers[address]
    if method == "isOpen" then return s.open[to] == true end
    if method == "open" then s.open[to] = true; return true end
    if method == "close" then s.open[to] = nil; return true end
    if method == "send" and to == CLIENT and clientOpen[port] then
      queue[#queue + 1] = table.pack("modem_message", CLIENT, address, port, 0, ...)
    end
  end,
})

provide("event", {
  listen = function(_, fn) servers[current].listener = fn end,
  ignore = function() end,
  pull = function(timeout)
    local signal = table.remove(queue, 1)
    if signal then
      return table.unpack(signal, 1, signal.n)
    end
    clock = clock + timeout -- nothing comes: the time runs out
    return nil
  end,
})

local net = require("pk.net")
local proto = net.protocol({ tag = "pktest", port = 99 })

-- A server named `name` that answers "echo" with its name and the args.
local function startServer(address, name)
  servers[address] = { open = {} }
  current = address
  return net.serve(proto, function(from, msg)
    if msg.op == "where" then
      if msg[1] == nil or msg[1] == name then return { "here", name } end
      return nil
    end
    if msg.op == "echo" then return { "ok", name, from, msg[1] } end
    return { "err", "unknown op" }
  end)
end

local function reset()
  servers, queue, clientOpen = {}, {}, {}
end

test("encode and decode give back the message", function()
  local m = proto:decode(proto:encode("x", 5, "a", nil, true))
  eq(m.op, "x"); eq(m.id, 5); eq(m.n, 3); eq(m[1], "a"); eq(m[2], nil); eq(m[3], true)
  eq(proto:decode("other", 1, "x", 5), nil, "other protocol")
  eq(proto:decode("pktest", 2, "x", 5), nil, "other version")
  ok(not pcall(proto.encode, proto, "x", 1, 1, 2, 3, 4, 5), "at most 4 args")
end)

test("the only server is found and answers; the sender address comes along", function()
  reset()
  startServer("s1000000-0000-4000-8000-000000000001", "amt")
  local client = net.client(proto)
  local server = client:server()
  eq(server.name, "amt")
  local answer, from = client:request(nil, "echo", "hi")
  eq(answer[1], "ok"); eq(answer[2], "amt")
  eq(answer[3], CLIENT, "the server sees who sent it")
  eq(answer[4], "hi")
  eq(from.name, "amt")
  eq(clientOpen[99], nil, "the client closes the port again")
end)

test("with several servers: refused without a name, chosen by name", function()
  reset()
  startServer("s1000000-0000-4000-8000-000000000001", "amt")
  startServer("s2000000-0000-4000-8000-000000000002", "basis2")
  local client = net.client(proto)
  local none, reason, list = client:server()
  eq(none, nil); eq(reason, "several"); eq(#list, 2)
  eq(client:server("basis2").address, "s2000000-0000-4000-8000-000000000002")
  eq(client:request("amt", "echo", 1)[2], "amt")
  eq(client:request("basis2", "echo", 1)[2], "basis2")
end)

test("no server: noserver; a server that stops answering: timeout", function()
  reset()
  local client = net.client(proto)
  eq(select(2, client:server()), "noserver")
  startServer("s1000000-0000-4000-8000-000000000001", "amt")
  eq(client:request(nil, "echo", 1)[2], "amt")
  servers["s1000000-0000-4000-8000-000000000001"].mute = true
  local before = clock
  eq(select(2, client:request(nil, "echo", 1)), "timeout")
  eq(clock - before, 2, "waited the timeout")
  eq(next(client.found), nil, "forgot the server")
end)

test("a fixed server in the config is used without searching", function()
  reset()
  startServer("s2000000-0000-4000-8000-000000000002", "basis2")
  local path = os.tmpname()
  local file = io.open(path, "w")
  file:write('{ server = "s2000000-0000-4000-8000-000000000002", realm = "basis2" }')
  file:close()
  provide("serialization", { unserialize = function(s) return load("return " .. s)() end })
  local client = net.client(proto, { config = path })
  eq(client:server().address, "s2000000-0000-4000-8000-000000000002")
  eq(client:request(nil, "echo", 1)[2], "basis2")
  os.remove(path)
end)

test("a server on this computer is asked directly", function()
  reset()
  local here = { name = "local", handle = function(_, from, msg) return { "ok", from, msg.op } end }
  local client = net.client(proto, { here = function() return here end })
  local server = client:server()
  ok(server.here)
  eq(net.describe(server), "local (" .. CLIENT:sub(1, 8) .. ", this computer)")
  local answer = client:request(nil, "echo")
  eq(answer[2], CLIENT); eq(answer[3], "echo")
end)

test("pin: a first contact must be trusted; a changed address is refused", function()
  reset()
  local saved = {}
  provide("serialization", {
    unserialize = function(s) return load("return " .. s)() end,
    serialize = function(t)
      local parts = {}
      for name, address in pairs(t.trusted or {}) do
        parts[#parts + 1] = string.format("[%q] = %q", name, address)
      end
      return "{ trusted = {" .. table.concat(parts, ", ") .. "} }"
    end,
  })
  provide("filesystem", { makeDirectory = function() end, path = function(p) return p end })
  local path = os.tmpname()
  local REAL = "s1000000-0000-4000-8000-000000000001"
  local FAKE = "f0000000-0000-4000-8000-00000000000f"
  startServer(REAL, "dns.pk")
  local client = net.client(proto, { config = path, pin = true })
  local none, reason, list = client:server()
  eq(none, nil); eq(reason, "untrusted"); eq(list[1].address, REAL)
  client:trust("dns.pk", REAL)
  eq(client:server().address, REAL, "trusted now")
  eq(client:trusted()["dns.pk"], REAL)
  startServer(FAKE, "dns.pk")
  client:forget()
  eq(client:server().address, REAL, "a fake of the same name is ignored")
  servers[REAL] = nil
  client:forget()
  none, reason, list = client:server()
  eq(reason, "changed"); eq(list[1].address, FAKE); eq(list[1].trusted, REAL)
  os.remove(path)
end)
