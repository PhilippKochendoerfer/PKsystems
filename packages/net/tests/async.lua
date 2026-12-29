-- Tests of the pk.net parts that do not wait: requestAsync, and servers
-- that answer later. An imitation of OpenOS listeners and timers on one
-- computer ("here") with one network card, and other cards on the bus.
-- Run on the PC: python tools/net/net.py net

local HERE = "c0000000-0000-4000-8000-000000000001"

local clock = 0
local listeners = {}   -- list of { name, fn }
local timers = {}      -- id -> { at, fn }
local nextTimer = 0
local open = {}
local others = {}      -- address -> function(from, port, ...) for other cards
local sent = 0

local function signal(name, ...)
  local copy = {}
  for i, l in ipairs(listeners) do copy[i] = l end
  for _, l in ipairs(copy) do
    if l.name == name then l.fn(name, ...) end
  end
end

-- A message arrives at this computer's card.
local function arrive(from, port, ...)
  if open[port] then
    signal("modem_message", HERE, from, port, 0, ...)
  end
end

local function at(seconds, fn)
  nextTimer = nextTimer + 1
  timers[nextTimer] = { at = clock + seconds, fn = fn }
  return nextTimer
end

-- Lets `seconds` pass: timers fire in order.
local function pass(seconds)
  local target = clock + seconds
  while true do
    local id, first
    for i, t in pairs(timers) do
      if t.at <= target and (not first or t.at < first.at) then id, first = i, t end
    end
    if not id then break end
    timers[id] = nil
    clock = first.at
    first.fn()
  end
  clock = target
end

provide("computer", {
  uptime = function() return clock end,
  address = function() return "computer" end,
})

local modem = {
  address = HERE,
  isOpen = function(port) return open[port] == true end,
  open = function(port) open[port] = true; return true end,
  close = function(port) open[port] = nil; return true end,
  send = function(address, port, ...)
    sent = sent + 1
    if others[address] then others[address](HERE, port, ...) end
  end,
  broadcast = function(port, ...)
    sent = sent + 1
    for _, card in pairs(others) do card(HERE, port, ...) end
  end,
}

provide("component", {
  isAvailable = function(kind) return kind == "modem" end,
  modem = modem,
  list = function()
    local done = false
    return function() if not done then done = true; return HERE end end
  end,
  invoke = function(address, method, ...)
    return modem[method](...)
  end,
})

provide("event", {
  listen = function(name, fn) listeners[#listeners + 1] = { name = name, fn = fn } end,
  ignore = function(name, fn)
    for i, l in ipairs(listeners) do
      if l.name == name and l.fn == fn then table.remove(listeners, i); return end
    end
  end,
  timer = function(seconds, fn) return at(seconds, fn) end,
  cancel = function(id) timers[id] = nil end,
  pull = function(timeout) pass(timeout or 0) end,
})

local net = require("pk.net")
local proto = net.protocol({ tag = "pktest", port = 99, timeout = 1, wait = 3 })

-- Another card that answers `where` with its name, and "echo" after
-- `delay` seconds (nil: never).
local function remote(address, name, delay)
  others[address] = function(from, port, ...)
    local msg = proto:decode(...)
    if not msg then return end
    local function answer(op, ...)
      arrive(address, port, proto:encode(op, msg.id, ...))
    end
    if msg.op == "where" then
      answer("here", name)
    elseif msg.op == "echo" and delay then
      at(delay, function() answer("ok", name, msg[1]) end)
    end
  end
end

test("requestAsync finds the server, asks, and calls back without waiting", function()
  others = {}
  remote("a0000000-0000-4000-8000-00000000000a", "amt", 0.5)
  local client = net.client(proto)
  local got, server
  client:requestAsync(nil, function(answer, s) got, server = answer, s end, "echo", "hi")
  eq(got, nil, "nothing yet")
  pass(1)   -- the `where` time ends: one server, request sent
  eq(got, nil, "still waiting for the answer")
  pass(0.5)
  ok(got, "answered")
  eq(got[1], "ok"); eq(got[2], "amt"); eq(got[3], "hi")
  eq(server.name, "amt")
  eq(#listeners, 0, "listener gone")
  eq(open[99], nil, "port closed again")
end)

test("requestAsync: timeout, and the server is forgotten", function()
  others = {}
  remote("a0000000-0000-4000-8000-00000000000a", "amt", nil)
  local client = net.client(proto)
  local got, why = "none", nil
  client:requestAsync(nil, function(answer, w) got, why = answer, w end, "echo", "hi")
  pass(1 + 3)
  eq(got, nil); eq(why, "timeout")
  eq(next(client.found), nil, "forgotten")
end)

test("requestAsync: no server, and several servers", function()
  others = {}
  local client = net.client(proto)
  local why
  client:requestAsync(nil, function(_, w) why = w end, "echo")
  pass(1)
  eq(why, "noserver")
  remote("a0000000-0000-4000-8000-00000000000a", "amt", 0)
  remote("b0000000-0000-4000-8000-00000000000b", "basis2", 0)
  local list
  client:requestAsync(nil, function(_, w, servers) why, list = w, servers end, "echo")
  pass(1)
  eq(why, "several"); eq(#list, 2)
end)

test("two requests at once share one listener", function()
  others = {}
  remote("a0000000-0000-4000-8000-00000000000a", "amt", 0.2)
  local client = net.client(proto)
  client:serverAsync("amt", function() end) -- found and kept
  pass(1)
  local a, b
  client:requestAsync("amt", function(x) a = x end, "echo", 1)
  client:requestAsync("amt", function(x) b = x end, "echo", 2)
  eq(#listeners, 1)
  pass(0.2)
  eq(a[3], 1); eq(b[3], 2)
  eq(#listeners, 0)
end)

test("a server may answer later with reply", function()
  others = {}
  listeners = {}
  local later
  local service = net.serve(proto, function(from, msg, now, reply)
    later = reply
    return nil
  end)
  local answers = {}
  others["c0000000-0000-4000-8000-00000000000c"] = function(from, port, ...)
    answers[#answers + 1] = table.pack(...)
  end
  arrive("c0000000-0000-4000-8000-00000000000c", 99, proto:encode("slow", 7))
  eq(#answers, 0, "no answer yet")
  later({ "ok", "done" })
  later({ "ok", "twice" })
  eq(#answers, 1, "one answer only")
  local msg = proto:decode(table.unpack(answers[1], 1, answers[1].n))
  eq(msg.id, 7); eq(msg.op, "ok"); eq(msg[1], "done")
  service.stop()
end)

test("request to a local server that answers later", function()
  others = {}
  listeners = {}
  local pending
  local local_server = {
    name = "amt",
    handle = function(_, from, msg, now, reply)
      pending = reply
      at(1, function() pending({ "ok", "late" }) end)
    end,
  }
  local client = net.client(proto, { here = function() return local_server end })
  local answer, server = client:request(nil, "slow")
  eq(answer[2], "late"); ok(server.here)
end)
