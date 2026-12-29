-- pk.dns: names for network cards, for every computer.
--
--   local dns = require("pk.dns")
--   dns.lookup("shop.amt")              -- "3f2a9c1e-...", server, owner
--   dns.resolve("shop.amt")             -- the address; an address stays
--   dns.register("shop.amt")            -- this computer's card, as yours
--   dns.remove("shop.amt")
--
-- Errors are nil and a reason: "noserver", "several", "timeout",
-- "unknown", "denied" (with the auth server to log in at), "taken", ...
-- Every function takes `at` last: the name of the dns server, nil for
-- the default one. Nothing here asks or prints anything.
--
-- Not security (D6): names prevent mistakes, not players who want to
-- get around them.

local computer = require("computer")
local net = require("pk.net")
local protocol = require("pk.dns.protocol")

local dns = {}

dns.CONFIG = "/etc/pk/dns.cfg"

-- The server logic, when dnsd runs on this computer (package
-- dns-server).
local function localServer()
  local server = package.loaded["pk.dns.server"]
  return type(server) == "table" and server.running or nil
end

-- pin: a dns server found by broadcast is used only once trusted; it
-- vouches for every other address, so it must be the real one (#45).
local client = net.client(protocol, { config = dns.CONFIG, here = localServer, pin = true })

-- Kept until reboot: OpenOS shares loaded modules between programs
-- (read in OpenOS 1.8.9, lib/package.lua).
local cache = {}  -- (at or "") .. "|" .. name -> { address, owner, server, ends }

dns.address = net.address
dns.describe = net.describe
dns.isAddress = protocol.isAddress
dns.normalize = protocol.normalize

function dns.find(name)
  return client:find(name)
end

function dns.server(at)
  return client:server(at)
end

function dns.forget()
  client:forget()
  cache = {}
end

-- Trusts `address` as the dns server `name` from now on (address nil:
-- no longer). A program asks its player first: dns.server returns nil,
-- "untrusted", {server} on a first contact.
function dns.trust(name, address)
  if address ~= nil and not protocol.isAddress(address) then
    return nil, "bad address"
  end
  client:trust(name, address and address:lower())
  cache = {}
  return true
end

-- The trusted dns servers: name -> address.
function dns.trusted()
  return client:trusted()
end

-- ok, value -> value, server  /  err, why[, extra] -> nil, why, extra
local function result(answer, reason, servers)
  if not answer then
    return nil, reason, servers
  end
  if answer[1] == "ok" then
    return answer[2], reason
  end
  return nil, answer[2] or "error", answer[3]
end

-- The address of a name, the server that answered and the owner; or
-- nil and why ("unknown": no such name). Kept for protocol.TTL seconds.
function dns.lookup(name, at)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  local key = (at or "") .. "|" .. stored
  local now = computer.uptime()
  local hit = cache[key]
  if hit and now < hit.ends then
    return hit.address, hit.server, hit.owner
  end
  local answer, reason, servers = client:request(at, "lookup", stored)
  if not answer then
    return nil, reason, servers
  end
  if answer[1] ~= "ok" then
    return nil, answer[2] or "error"
  end
  cache[key] = { address = answer[2], owner = answer[3], server = reason, ends = now + protocol.TTL }
  return answer[2], reason, answer[3]
end

-- A name or an address -> the address. For programs that take either.
function dns.resolve(nameOrAddress, at)
  if protocol.isAddress(nameOrAddress) then
    return nameOrAddress:lower()
  end
  return dns.lookup(nameOrAddress, at)
end

-- Gives `name` to `address` (default: this computer's card), owned by
-- the account this computer is logged in as at the dns server's auth
-- server. Returns the name and the server, or nil, why and, for
-- "denied", the name of that auth server (nil: its only one).
function dns.register(name, address, at)
  cache = {}
  return result(client:request(at, "register", name, address))
end

function dns.remove(name, at)
  cache = {}
  return result(client:request(at, "remove", name))
end

-- The names of an account (nil: the one this computer is logged in as,
-- at the dns server's auth server), as a sorted list of { name, address
-- (nil: none) }; then the server and the account. Or nil, why and, for
-- "denied", the auth server.
function dns.list(account, at)
  local names, start = {}, 1
  local server, owner
  repeat
    local answer, reason, extra = client:request(at, "list", account, start)
    if not answer then
      return nil, reason, extra
    end
    if answer[1] ~= "ok" then
      return nil, answer[2] or "error", answer[3]
    end
    server, owner = reason, answer[5]
    for line in (answer[2] or ""):gmatch("[^\n]+") do
      local name, address = line:match("^(%S+) (%S+)$")
      names[#names + 1] = { name = name, address = address ~= "-" and address or nil }
    end
    start = answer[4]
  until not start
  return names, server, owner
end

local REASONS = {
  noserver = "no dns server answers",
  untrusted = "this dns server is not trusted yet (dns trust)",
  changed = "the dns server answers from another address than the trusted one",
  several = "several dns servers answer; choose one with --at=NAME",
  timeout = "the dns server does not answer",
  unknown = "no such name",
  denied = "not logged in",
  taken = "this name belongs to someone else",
  ["no address"] = "this domain is taken, but has no address yet",
  ["not a domain"] = "only a domain (one part, e.g. pk) has an owner",
  noauth = "the dns server cannot reach its auth server",
  ["not owner"] = "this name belongs to someone else",
  ["bad address"] = "that is not a card address",
}

function dns.explain(reason)
  return REASONS[reason] or tostring(reason)
end

-- For commands: the server to use, or nil, a text that also lists the
-- servers when several answer, the reason and the servers.
function dns.choose(at)
  local server, reason, servers = dns.server(at)
  if server then
    return server
  end
  if reason == "untrusted" or reason == "changed" then
    return nil, dns.explain(reason), reason, servers
  end
  local text = dns.explain(reason)
  for _, s in ipairs(servers or {}) do
    text = text .. "\n  --at=" .. tostring(s.name) .. "   " .. dns.describe(s)
  end
  return nil, text, reason, servers
end

return dns
