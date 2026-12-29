-- logout: end the login of this computer. See: man logout
--
-- After a short login (login --once) this ends only that one: a
-- permanent login underneath stays.

local shell = require("shell")
local auth = require("pk.auth")

local _, options = shell.parse(...)
local at = type(options.at) == "string" and options.at or nil

local account, server = auth.logout(at)
if not account then
  local _, text = auth.choose(at)
  io.stderr:write("logout: " .. (text or auth.explain(server)) .. "\n")
  os.exit(1)
end
if account == true then
  print("Not logged in at " .. auth.describe(server) .. ".")
  return
end
print("Logged out " .. account .. " at " .. auth.describe(server) .. ".")
local still = auth.whoami(server.name)
if still then
  print("This computer counts as " .. still .. " again (logout once more to end that).")
end
