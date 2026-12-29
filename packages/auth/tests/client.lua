-- Tests of pk.auth (the client library) against a server on the same
-- computer, so without the network. The network part is tested in
-- Ocelot. Run on the PC: python tools/net/net.py auth

local clock = 0
provide("computer", {
  uptime = function() return clock end,
  address = function() return "dddddddd-0000-4000-8000-000000000004" end,
})
provide("component", { isAvailable = function() return false end })
provide("event", {})

local server = require("pk.auth.server")
local sha256 = require("pk.auth.sha256")
local auth = require("pk.auth")

local n = 0
server.running = server.new({
  name = "amt",
  random = function(k) n = n + 1; return ("%0" .. k .. "d"):format(n) end,
  hash = sha256.hex,
})

test("the server on this computer is found without the network", function()
  local s = auth.server()
  eq(s.name, "amt")
  ok(s.here)
end)

test("a server of another name is not the one on this computer", function()
  local s, reason = auth.server("basis2")
  eq(s, nil)
  eq(reason, "noserver")
  eq(auth.server("amt").name, "amt")
  eq(auth.describe(auth.server()), "amt (dddddddd, this computer)")
end)

test("logging in tells which server answered", function()
  auth.new("anna_b", "pass")
  local name, server = auth.login("anna_b", "pass", true, "amt")
  eq(name, "anna_b")
  eq(server.name, "amt")
  eq(select(2, auth.login("anna_b", "pass", true, "basis2")), "noserver")
  ok(auth.logout())
end)

test("new, login, whoami, who, passwd, logout", function()
  eq(auth.new("Kochi42", "pass"), "kochi42")
  eq(auth.whoami(), nil)
  eq(select(2, auth.login("kochi42", "falsch", true)), "wrong")
  eq(auth.login("kochi42", "pass", true), "kochi42")
  eq(auth.whoami(), "kochi42")
  eq(auth.who(auth.address()), "kochi42")
  ok(auth.passwd("pass", "neues"))
  ok(auth.logout())
  eq(auth.whoami(), nil)
  eq(auth.login("kochi42", "neues", false), "kochi42")
  eq(auth.whoami(), "kochi42")
  clock = clock + 301
  eq(auth.whoami(), nil, "grant ended")
end)

test("on the server itself, accounts are created directly and checked", function()
  local saved = server.running
  server.running = server.new({
    name = "amt", create = "onsite", hash = sha256.hex,
    random = function(k) return ("x"):rep(k) end,
  })
  eq(auth.new("PK_Builder", "pass"), "pk_builder", "also with create = onsite")
  ok(server.running.data.accounts.pk_builder.checked)
  eq(#server.running.data.accounts.pk_builder.salt, 32, "16 bytes of salt")
  server.running = saved
end)

test("reasons have a text", function()
  eq(auth.explain("wrong"), "wrong password")
  eq(auth.explain("something"), "something")
end)
