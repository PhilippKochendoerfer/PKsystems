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

test("new, login, whoami, who, passwd, logout", function()
  eq(auth.new("Kochi42", "pw"), "kochi42")
  eq(auth.whoami(), nil)
  eq(select(2, auth.login("kochi42", "falsch", true)), "wrong")
  eq(auth.login("kochi42", "pw", true), "kochi42")
  eq(auth.whoami(), "kochi42")
  eq(auth.who(auth.address()), "kochi42")
  ok(auth.passwd("pw", "neu"))
  ok(auth.logout())
  eq(auth.whoami(), nil)
  eq(auth.login("kochi42", "neu", false), "kochi42")
  eq(auth.whoami(), "kochi42")
  clock = clock + 301
  eq(auth.whoami(), nil, "grant ended")
end)

test("reasons have a text", function()
  eq(auth.explain("wrong"), "wrong password")
  eq(auth.explain("something"), "something")
end)
