-- Tests of pk.auth.protocol. Run on the PC: python tools/net/net.py auth

local protocol = require("pk.auth.protocol")

test("account names are Minecraft names, stored in lower case", function()
  eq(protocol.normalize("Kochi42"), "kochi42")
  eq(protocol.normalize("PK_Builder"), "pk_builder")
  eq(protocol.normalize("abc"), "abc")
  eq(protocol.normalize(("a"):rep(16)), ("a"):rep(16))
end)

test("bad account names are refused with a reason", function()
  for _, name in ipairs({ "ab", ("a"):rep(17), "kochi-42", "kochi 42", "kö42", "" }) do
    local result, reason = protocol.normalize(name)
    eq(result, nil, name)
    ok(type(reason) == "string", "reason for " .. name)
  end
  eq(protocol.normalize(nil), nil)
end)

test("encode and decode give back the message", function()
  local m = protocol:decode(protocol:encode("who", 9, "3f2a9c1e-0b4d-4c7a-9e21-5d8f0a6b3c11"))
  eq(m.op, "who")
  eq(m.id, 9)
  eq(m.n, 1)
  ok(not pcall(protocol.encode, protocol, "x", 1, 1, 2, 3, 4, 5), "5 args refused")
end)

test("other messages are ignored", function()
  eq(protocol:decode("pkdns", 1, "resolve", 1), nil)
  eq(protocol:decode("pkauth", 2, "who", 1), nil, "other version")
  eq(protocol:decode("pkauth", 1, "who", "1"), nil, "id not a number")
end)
