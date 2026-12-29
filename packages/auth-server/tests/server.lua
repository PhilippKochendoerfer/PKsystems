-- Tests of pk.auth.server. Run on the PC: python tools/net/net.py auth

local server = require("pk.auth.server")
local sha256 = require("pk.auth.sha256")

local HOME = "aaaaaaaa-0000-4000-8000-000000000001"   -- kochi42's computer
local SHARED = "bbbbbbbb-0000-4000-8000-000000000002" -- a shared computer
local OTHER = "cccccccc-0000-4000-8000-000000000003"

local function newServer(options)
  options = options or {}
  local counter = 0
  options.random = function(n)
    counter = counter + 1
    return ("%0" .. n .. "d"):format(counter):sub(1, n)
  end
  options.hash = sha256.hex
  local saves = 0
  options.save = function() saves = saves + 1 end
  local s = server.new(options)
  return s, function() return saves end
end

local function msg(op, ...)
  local m = table.pack(...)
  m.op, m.id = op, 1
  return m
end

test("an account is created on site, with a salted password", function()
  local s, saves = newServer()
  eq(s:create("Kochi42", "geheim"), "kochi42")
  local a = s.data.accounts.kochi42
  ok(a.checked, "checked on site")
  ok(a.hash ~= "geheim" and #a.hash == 64, "stored as a hash")
  eq(saves(), 1)
  eq(select(2, s:create("kochi42", "x")), "exists")
  eq(s:create("ab", "x"), nil, "name too short")
  eq(s:create("anna_b", ""), nil, "empty password refused")
  eq(select(2, s:create("anna_b", "abc")), "short password", "3 characters refused")
  ok(s:create("anna_b", "abcd"), "4 characters taken")
end)

test("the same password gives different hashes for different accounts", function()
  local s = newServer()
  s:create("kochi42", "same")
  s:create("anna_b", "same")
  ok(s.data.accounts.kochi42.hash ~= s.data.accounts.anna_b.hash)
end)

test("where answers with the server name, also when asked by name", function()
  local s = newServer({ name = "amt" })
  local r = s:handle(OTHER, msg("where"), 0)
  eq(r[1], "here"); eq(r[2], "amt")
  eq(s:handle(OTHER, msg("where", "amt"), 0)[2], "amt")
  eq(s:handle(OTHER, msg("where", "basis2"), 0), nil, "other name: no answer")
end)

test("a wrong password is refused, an unknown account too", function()
  local s = newServer()
  s:create("kochi42", "geheim")
  eq(s:handle(HOME, msg("login", "kochi42", "falsch", true), 0)[2], "wrong")
  eq(s:handle(HOME, msg("login", "nobody", "geheim", true), 0)[2], "unknown")
  eq(s:who(HOME, 0), nil)
end)

test("a permanent login makes the address belong to the account", function()
  local s, saves = newServer()
  s:create("kochi42", "geheim")
  local r = s:handle(HOME, msg("login", "Kochi42", "geheim", true), 0)
  eq(r[1], "ok"); eq(r[2], "kochi42")
  eq(s:who(HOME, 1e9), "kochi42", "still after a long time")
  eq(s:handle(OTHER, msg("who", HOME), 0)[2], "kochi42")
  eq(saves(), 2)
end)

test("a grant ends after 5 minutes", function()
  local s = newServer()
  s:create("kochi42", "geheim")
  s:handle(SHARED, msg("login", "kochi42", "geheim", false), 100)
  eq(s:who(SHARED, 100 + 299), "kochi42")
  eq(s:who(SHARED, 100 + 300), nil)
  eq(s:handle(OTHER, msg("who", SHARED), 401)[2], "unknown")
end)

test("logout ends trust and grant", function()
  local s = newServer()
  s:create("kochi42", "geheim")
  s:handle(HOME, msg("login", "kochi42", "geheim", true), 0)
  s:handle(SHARED, msg("login", "kochi42", "geheim", false), 0)
  s:handle(HOME, msg("logout"), 0)
  s:handle(SHARED, msg("logout"), 0)
  eq(s:who(HOME, 0), nil)
  eq(s:who(SHARED, 0), nil)
  eq(next(s.data.accounts.kochi42.addresses), nil)
end)

test("an address belongs to one account: the last login wins", function()
  local s = newServer()
  s:create("kochi42", "alice1")
  s:create("anna_b", "bobby1")
  s:handle(SHARED, msg("login", "kochi42", "alice1", true), 0)
  s:handle(SHARED, msg("login", "anna_b", "bobby1", true), 0)
  eq(s:who(SHARED, 0), "anna_b")
  eq(s.data.accounts.kochi42.addresses[SHARED], nil)
end)

test("a short login covers a permanent one for its time only", function()
  local s = newServer()
  s:create("alice", "alice1")
  s:create("bob", "bobby1")
  s:handle(SHARED, msg("login", "alice", "alice1", true), 0)
  s:handle(SHARED, msg("login", "bob", "bobby1", false), 100)
  eq(s:who(SHARED, 150), "bob", "Bob for 5 minutes")
  eq(s:who(SHARED, 400), "alice", "then Alice again")
  s:handle(SHARED, msg("login", "bob", "bobby1", false), 500)
  eq(s:handle(SHARED, msg("logout"), 510)[2], "bob", "logout ends Bob's grant")
  eq(s:who(SHARED, 510), "alice", "and leaves Alice")
  eq(s:handle(SHARED, msg("logout"), 520)[2], "alice")
  eq(s:who(SHARED, 520), nil)
end)

test("passwd needs a login and the old password", function()
  local s = newServer()
  s:create("kochi42", "altes")
  eq(s:handle(HOME, msg("passwd", "altes", "neues"), 0)[2], "denied")
  s:handle(HOME, msg("login", "kochi42", "altes", true), 0)
  eq(s:handle(HOME, msg("passwd", "falsch", "neues"), 0)[2], "wrong")
  eq(s:handle(HOME, msg("passwd", "altes", "neues"), 0)[1], "ok")
  eq(s:handle(OTHER, msg("login", "kochi42", "altes", false), 0)[2], "wrong")
  eq(s:handle(OTHER, msg("login", "kochi42", "neues", false), 0)[1], "ok")
end)

test("account tells whether an account exists", function()
  local s = newServer()
  s:create("kochi42", "geheim")
  local r = s:handle(OTHER, msg("account", "Kochi42"), 0)
  eq(r[1], "ok"); eq(r[2], "kochi42")
  eq(s:handle(OTHER, msg("account", "nobody"), 0)[2], "unknown")
end)

test("accounts over the network, unless create = onsite", function()
  local s = newServer()
  eq(s:handle(HOME, msg("new", "Kochi42", "pass"), 0)[2], "kochi42")
  eq(s.data.accounts.kochi42.checked, false, "not checked")
  eq(s:handle(HOME, msg("new", "kochi42", "pass"), 0)[2], "exists")
  local onsite = newServer({ create = "onsite" })
  eq(onsite:handle(HOME, msg("new", "kochi42", "pass"), 0)[2], "on site only")
end)

test("admin: reset, remove and list", function()
  local s = newServer()
  s:create("kochi42", "altes")
  s:create("anna_b", "anna")
  s:handle(HOME, msg("login", "kochi42", "altes", true), 0)
  ok(s:reset("kochi42", "neues"))
  eq(s:handle(OTHER, msg("login", "kochi42", "neues", false), 0)[1], "ok")
  ok(s:remove("kochi42"))
  eq(s:who(HOME, 0), nil)
  eq(s:who(OTHER, 0), nil)
  eq(table.concat(s:list(), ","), "anna_b")
end)

test("saved data loads again with the same trust", function()
  local s = newServer()
  s:create("kochi42", "geheim")
  s:handle(HOME, msg("login", "kochi42", "geheim", true), 0)
  local again = newServer({ data = s.data })
  eq(again:who(HOME, 0), "kochi42")
  eq(again:handle(OTHER, msg("login", "kochi42", "geheim", false), 0)[1], "ok")
end)

test("unknown ops and malformed questions get an error", function()
  local s = newServer()
  eq(s:handle(HOME, msg("dance"), 0)[2], "unknown op")
  eq(s:handle(HOME, msg("who"), 0)[2], "malformed")
end)
