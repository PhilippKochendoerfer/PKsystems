-- logout: this computer no longer belongs to an account. See: man logout

local shell = require("shell")
local auth = require("pk.auth")

local _, options = shell.parse(...)
local at = type(options.at) == "string" and options.at or nil

local ok, server = auth.logout(at)
if not ok then
  local _, text = auth.choose(at)
  io.stderr:write("logout: " .. (text or auth.explain(server)) .. "\n")
  os.exit(1)
end
print("Logged out at " .. auth.describe(server) .. ".")
