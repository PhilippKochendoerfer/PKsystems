-- whoami: the account this computer is logged in as. See: man whoami

local auth = require("pk.auth")

local name, reason = auth.whoami()
if name then
  print(name)
elseif reason == "unknown" then
  print("not logged in")
else
  io.stderr:write("whoami: " .. auth.explain(reason) .. "\n")
  os.exit(1)
end
