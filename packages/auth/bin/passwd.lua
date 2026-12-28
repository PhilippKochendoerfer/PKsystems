-- passwd: change the password of the account this computer is logged
-- in as. See: man passwd

local auth = require("pk.auth")

local old = auth.readPassword("Old password: ")
if not old then
  os.exit(1)
end
io.write("\n")
local new = auth.readPassword("New password: ")
io.write("\n")
local again = auth.readPassword("Repeat it: ")
io.write("\n")
if not new or new ~= again then
  io.stderr:write("passwd: the passwords differ\n")
  os.exit(1)
end
local ok, reason = auth.passwd(old, new)
if not ok then
  io.stderr:write("passwd: " .. auth.explain(reason) .. "\n")
  os.exit(1)
end
print("Password changed.")
