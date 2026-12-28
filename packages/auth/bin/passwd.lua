-- passwd: change the password of the account this computer is logged
-- in as. See: man passwd

local shell = require("shell")
local auth = require("pk.auth")

local _, options = shell.parse(...)
local at = type(options.at) == "string" and options.at or nil

local function fail(text)
  io.stderr:write("passwd: " .. text .. "\n")
  os.exit(1)
end

local server, text = auth.choose(at)
if not server then
  fail(text)
end
print("Auth server: " .. auth.describe(server))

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
  fail("the passwords differ")
end
local ok, reason = auth.passwd(old, new, server.name)
if not ok then
  fail(auth.explain(reason))
end
print("Password changed.")
