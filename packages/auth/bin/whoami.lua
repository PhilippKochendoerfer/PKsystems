-- whoami: the account this computer is logged in as. See: man whoami

local shell = require("shell")
local auth = require("pk.auth")

local _, options = shell.parse(...)
local at = type(options.at) == "string" and options.at or nil

local server, text = auth.choose(at)
if not server then
  io.stderr:write("whoami: " .. text .. "\n")
  os.exit(1)
end
local name, reason = auth.whoami(server.name)
if name then
  print(name .. " at " .. auth.describe(server))
elseif reason == "unknown" then
  print("not logged in at " .. auth.describe(server))
else
  io.stderr:write("whoami: " .. auth.explain(reason) .. "\n")
  os.exit(1)
end
