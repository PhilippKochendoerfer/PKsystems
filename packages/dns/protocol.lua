-- pk.dns.protocol: what client and server of dns agree on.
--
-- Messages:  "pkdns", 1, op, id, args...  on port 53 (see pk.net).
--
--   where [name]              -> here, name
--   lookup name               -> ok, address, owner  / err, "unknown",
--                                "no address" (a domain held without one), why
--   register name [address]   -> ok, name            / err, why[, auth server]
--   remove name               -> ok, name            / err, why[, auth server]
--   list [account] [start]    -> ok, names, next, account / err, why[, auth server]
--                                names: "name address" lines (address "-" for
--                                none), from the start-th; next: where the
--                                rest begins, nil at the end. Without account:
--                                the sender's (needs a login).
--
-- register and remove need the sender's computer to be logged in at the
-- auth server the dns server trusts; "denied" names that auth server.

local net = require("pk.net")

-- wait: register asks the auth server first, which may take a broadcast
-- and a request (2 seconds each) before the answer.
local protocol = net.protocol({ tag = "pkdns", version = 1, port = 53, timeout = 2, wait = 6 })

protocol.TTL = 60         -- seconds a client keeps an answer
protocol.MAX_LABEL = 32
protocol.MAX_NAME = 64
protocol.MAX_LEVELS = 3
protocol.LIST_PART = 50   -- names per answer: 50 * 102 bytes fit a packet of
                          -- 8192 (read in OpenComputers master-MC1.12,
                          -- application.conf `maxNetworkPacketSize`)

local HEX = "%x%x%x%x"
local ADDRESS = "^" .. HEX .. HEX .. "%-" .. HEX .. "%-" .. HEX .. "%-"
  .. HEX .. "%-" .. HEX .. HEX .. HEX .. "$"

-- Whether text is a full card address, e.g.
-- 3f2a9c1e-0b4d-4c7a-9e21-5d8f0a6b3c11.
function protocol.isAddress(text)
  return type(text) == "string" and text:lower():match(ADDRESS) ~= nil
end

-- The name in its stored form (lower case), or nil and why not.
-- Parts between dots: a-z 0-9 -, start with a letter, do not end with -.
function protocol.normalize(name)
  if type(name) ~= "string" or name == "" then
    return nil, "empty name"
  end
  name = name:lower()
  if #name > protocol.MAX_NAME then
    return nil, "names have at most " .. protocol.MAX_NAME .. " characters"
  end
  if protocol.isAddress(name) then
    return nil, "a name must not look like an address"
  end
  local levels = 0
  for label in (name .. "."):gmatch("(.-)%.") do
    levels = levels + 1
    if label == "" then
      return nil, "empty part between dots"
    end
    if #label > protocol.MAX_LABEL then
      return nil, "parts have at most " .. protocol.MAX_LABEL .. " characters"
    end
    if not label:match("^[a-z][a-z0-9%-]*$") then
      return nil, "parts use a-z, 0-9 and -, and start with a letter"
    end
    if label:sub(-1) == "-" then
      return nil, "a part must not end with -"
    end
  end
  if levels > protocol.MAX_LEVELS then
    return nil, "names have at most " .. protocol.MAX_LEVELS .. " parts"
  end
  return name
end

-- The domain of a name, its last part: "kasse.shop.amt" -> "amt".
-- Only domains have an owner; every name below belongs to it.
function protocol.domain(name)
  return name:match("([^.]+)$")
end

return protocol
