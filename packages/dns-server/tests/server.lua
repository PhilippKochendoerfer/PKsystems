-- Tests of pk.dns.server and pk.dns.protocol, without network or files.
-- Run on the PC: python tools/net/net.py dns

local server = require("pk.dns.server")
local protocol = require("pk.dns.protocol")

local ALICE_PC = "a0000000-0000-4000-8000-00000000000a"
local BOB_PC = "b0000000-0000-4000-8000-00000000000b"
local STRANGER = "c0000000-0000-4000-8000-00000000000c"
local SHOP = "d0000000-0000-4000-8000-00000000000d"

local accounts = { [ALICE_PC] = "alice", [BOB_PC] = "bob" }

-- who answers at once, or later when `later` collects the callbacks.
local function newServer(later)
  return server.new({
    name = "amt",
    auth = "pksystems",
    who = function(address, callback)
      local function answer()
        if accounts[address] then callback(accounts[address]) else callback(nil, "unknown") end
      end
      if later then later[#later + 1] = answer else answer() end
    end,
  })
end

local function msg(op, ...)
  local m = table.pack(...)
  m.op, m.id = op, 1
  return m
end

-- The answer to a message, given now or through reply.
local function ask(s, sender, op, ...)
  local replied
  local answer = s:handle(sender, msg(op, ...), 0, function(a) replied = a end)
  return answer or replied
end

test("names: allowed and refused", function()
  eq(protocol.normalize("Shop.Amt"), "shop.amt")
  eq(protocol.normalize(""), nil)
  eq(protocol.normalize("a.b.c.d"), nil, "4 parts")
  eq(protocol.normalize("1shop"), nil, "starts with a digit")
  eq(protocol.normalize("shop-"), nil, "ends with -")
  eq(protocol.normalize("shop..amt"), nil)
  eq(protocol.normalize(SHOP), nil, "looks like an address")
  ok(protocol.isAddress(SHOP:upper()))
  eq(protocol.domain("kasse.shop.amt"), "amt")
  eq(protocol.domain("amt"), "amt")
end)

test("register, lookup, remove", function()
  local s = newServer()
  eq(ask(s, ALICE_PC, "lookup", "amt")[2], "unknown")
  local r = ask(s, ALICE_PC, "register", "Amt")
  eq(r[1], "ok"); eq(r[2], "amt")
  r = ask(s, BOB_PC, "lookup", "amt")
  eq(r[1], "ok"); eq(r[2], ALICE_PC, "the sender's card"); eq(r[3], "alice")
  eq(ask(s, ALICE_PC, "register", "shop.amt", SHOP)[1], "ok", "another card")
  eq(ask(s, ALICE_PC, "lookup", "shop.amt")[2], SHOP)
  eq(ask(s, ALICE_PC, "remove", "shop.amt")[1], "ok")
  eq(ask(s, ALICE_PC, "lookup", "shop.amt")[2], "unknown")
end)

test("subdomains belong to the owner of their domain", function()
  local s = newServer()
  eq(ask(s, BOB_PC, "register", "kasse.shop.amt")[1], "ok", "takes amt too")
  eq(s:owner("amt"), "bob")
  eq(s.data.names.amt.address, nil, "amt: a placeholder")
  local r = ask(s, ALICE_PC, "lookup", "amt")
  eq(r[2], "no address"); eq(r[3], "bob")
  eq(ask(s, ALICE_PC, "lookup", "kasse.shop.amt")[3], "bob")
  eq(ask(s, ALICE_PC, "lookup", "shop.amt")[2], "unknown", "no steps in between")
  eq(ask(s, ALICE_PC, "register", "amt")[2], "taken")
  eq(ask(s, ALICE_PC, "register", "x.amt")[2], "taken")
  eq(ask(s, ALICE_PC, "remove", "kasse.shop.amt")[2], "not owner")
  eq(ask(s, BOB_PC, "register", "amt")[1], "ok", "the owner gives amt an address")
  eq(ask(s, ALICE_PC, "lookup", "amt")[2], BOB_PC)
end)

test("removing a domain removes everything below it", function()
  local s = newServer()
  ask(s, ALICE_PC, "register", "amt")
  ask(s, ALICE_PC, "register", "shop.amt")
  ask(s, ALICE_PC, "register", "kasse.shop.amt")
  ask(s, ALICE_PC, "register", "amtx")
  local name, count = s:remove("shop.amt", "alice")
  eq(name, "shop.amt"); eq(count, 1, "a subdomain alone")
  name, count = s:remove("amt")
  eq(count, 2)
  eq(table.concat(s:list(), ","), "amtx", "amtx is another domain")
end)

test("not logged in: denied, with the auth server to log in at", function()
  local s = newServer()
  local r = ask(s, STRANGER, "register", "mine")
  eq(r[1], "err"); eq(r[2], "denied"); eq(r[3], "pksystems")
  eq(ask(s, STRANGER, "lookup", "mine")[2], "unknown", "nothing registered")
  eq(ask(s, STRANGER, "register", "x", "not-an-address")[2], "denied", "who first")
  eq(ask(s, ALICE_PC, "register", "x", "not-an-address")[2], "bad address")
end)

test("the auth server answers later: so does register", function()
  local later = {}
  local s = newServer(later)
  local replied
  local now = s:handle(ALICE_PC, msg("register", "amt"), 0, function(a) replied = a end)
  eq(now, nil, "no answer yet"); eq(replied, nil)
  later[1]()
  eq(replied[1], "ok"); eq(replied[2], "amt")
end)

test("no auth server: noauth", function()
  local s = server.new({ who = function(_, callback) callback(nil, "noserver") end })
  local r = ask(s, ALICE_PC, "register", "amt")
  eq(r[2], "noauth"); eq(r[3], "noserver")
end)

test("admins may change every name; add needs no account", function()
  local s = newServer()
  ask(s, ALICE_PC, "register", "amt")
  s:setAdmins({ "bob" })
  eq(ask(s, BOB_PC, "register", "amt", SHOP)[1], "ok", "admin changes Alice's name")
  eq(ask(s, BOB_PC, "register", "x.amt")[1], "ok", "and below it")
  eq(ask(s, BOB_PC, "remove", "x.amt")[1], "ok")
  eq(s:add("pk", SHOP, "carol"), "pk")
  eq(s.data.names.pk.owner, "carol")
  eq(s:add("dns.pk", SHOP), "dns.pk", "no owner, no rules")
  eq(s.data.names["dns.pk"].owner, nil)
  eq(s:add("x", "nope"), nil, "still a card address")
  eq(s.data.names.pk.owner, "carol", "dns.pk keeps pk's owner")
  eq(ask(s, ALICE_PC, "register", "y.dns.pk")[2], "taken")
  eq(s:add("x.new", SHOP), "x.new")
  eq(s:owner("x.new"), nil, "a new domain without owner")
end)

test("owner: a domain gets an owner, a new one no address", function()
  local s = newServer()
  eq(s:setOwner("PK", "carol"), "pk")
  eq(s.data.names.pk.address, nil); eq(s:owner("pk"), "carol")
  eq(ask(s, ALICE_PC, "register", "dns.pk")[2], "taken")
  eq(select(2, s:setOwner("dns.pk", "carol")), "not a domain")
  s:add("pk", SHOP)
  eq(s:setOwner("pk", "alice"), "pk")
  eq(s.data.names.pk.address, SHOP, "the address stays")
  eq(ask(s, ALICE_PC, "register", "dns.pk")[1], "ok")
end)

test("list: own names with a login, anyone's without", function()
  local s = newServer()
  ask(s, ALICE_PC, "register", "amt")
  ask(s, ALICE_PC, "register", "shop.amt", SHOP)
  ask(s, BOB_PC, "register", "x.bob")
  local r = ask(s, ALICE_PC, "list")
  eq(r[1], "ok"); eq(r[2], "amt " .. ALICE_PC .. "\nshop.amt " .. SHOP); eq(r[3], nil); eq(r[4], "alice")
  r = ask(s, STRANGER, "list", "Bob")
  eq(r[2], "bob -\nx.bob " .. BOB_PC, "a placeholder has no address"); eq(r[4], "bob")
  eq(ask(s, STRANGER, "list")[2], "denied")
  for i = 1, 60 do s:add("n" .. i .. ".amt", SHOP) end
  r = ask(s, ALICE_PC, "list")
  eq(r[3], 51, "the rest begins at 51")
  r = ask(s, ALICE_PC, "list", nil, 51)
  eq(select(2, r[2]:gsub("\n", "")) + 1, 12, "62 names: 50 and 12"); eq(r[3], nil)
end)

test("admin: list and remove", function()
  local saves = 0
  local s = newServer()
  s.save = function() saves = saves + 1 end
  ask(s, ALICE_PC, "register", "amt")
  ask(s, ALICE_PC, "register", "shop.amt")
  ask(s, BOB_PC, "register", "bob")
  eq(table.concat(s:list(), ","), "amt,bob,shop.amt")
  eq(table.concat(s:list("alice"), ","), "amt,shop.amt")
  eq(s:remove("bob"), "bob")
  eq(saves, 4)
  eq(ask(s, ALICE_PC, "where")[2], "amt")
  eq(s:handle(ALICE_PC, msg("where", "other"), 0), nil, "another name: no answer")
end)
