-- pk.auth.protocol: what client, server and services of auth agree on.
--
-- Messages:  "pkauth", 1, op, id, args...  on port 54 (see pk.net).
--
--   where [name]                      -> here, name
--   who address                       -> ok, account   / err, "unknown"
--   login account password permanent  -> ok, account   / err, why
--   logout                            -> ok, account
--   passwd old new                    -> ok            / err, why
--   new account password              -> ok, account   / err, why
--   account name                      -> ok, account   / err, "unknown"
--                                        (whether it exists; login tells it too)

local net = require("pk.net")

local protocol = net.protocol({ tag = "pkauth", version = 1, port = 54 })

protocol.GRANT = 300  -- seconds a short login lasts
protocol.WHO_TTL = 30 -- seconds a service may keep "who is address X?"
protocol.MIN_PASSWORD = 4 -- characters; only against typing slips (D6)

-- The one password rule, used by the server and, to ask again at once,
-- by the commands: at least MIN_PASSWORD characters.
function protocol.checkPassword(password)
  if type(password) ~= "string" or #password < protocol.MIN_PASSWORD then
    return nil, "short password"
  end
  return true
end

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

return protocol
