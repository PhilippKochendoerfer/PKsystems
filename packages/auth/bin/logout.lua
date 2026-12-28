-- logout: this computer no longer belongs to an account. See: man logout

local auth = require("pk.auth")

local ok, reason = auth.logout()
if not ok then
  io.stderr:write("logout: " .. auth.explain(reason) .. "\n")
  os.exit(1)
end
print("Logged out.")
