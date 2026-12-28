-- pk.auth.protocol: what client, server and services of auth agree on.
--
-- Messages over the network card, all on one port:
--
--   "pkauth", VERSION, op, id, args...
--
-- A packet has at most 8 parts (`maxNetworkPacketParts`, read in
-- OpenComputers master-MC1.12, application.conf), so a message has at
-- most 4 args. Parts are nil, boolean, number or string only.

local protocol = {}

protocol.PORT = 54
protocol.TAG = "pkauth"
protocol.VERSION = 1
protocol.MAX_ARGS = 4

protocol.TIMEOUT = 2  -- seconds to wait for an answer
protocol.GRANT = 300  -- seconds a correct password allows changes
protocol.WHO_TTL = 30 -- seconds a service may keep "who is address X?"

-- Account names are Minecraft player names: a-z A-Z 0-9 _, 3 to 16
-- characters (from knowledge, not looked up). Stored in lower case.
function protocol.normalize(name)
  if type(name) ~= "string" then
    return nil, "no account name"
  end
  if #name < 3 or #name > 16 then
    return nil, "account names have 3 to 16 characters"
  end
  if not name:match("^[%w_]+$") then
    return nil, "account names use a-z, 0-9 and _"
  end
  return name:lower()
end

-- The parts of a message, ready for modem.send / modem.broadcast.
function protocol.encode(op, id, ...)
  local n = select("#", ...)
  if n > protocol.MAX_ARGS then
    error("message has " .. n .. " args, at most " .. protocol.MAX_ARGS, 2)
  end
  return protocol.TAG, protocol.VERSION, op, id, ...
end

-- Reads the data parts of a modem_message (those after the distance).
-- Returns { op = ..., id = ..., [1] = arg1, ..., n = #args }, or nil and
-- why, for anything that is not a message of this protocol.
function protocol.decode(tag, version, op, id, ...)
  if tag ~= protocol.TAG then
    return nil, "not auth"
  end
  if version ~= protocol.VERSION then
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
function protocol.newId()
  return math.random(1, 0x7FFFFFFF)
end

return protocol
