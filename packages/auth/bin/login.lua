-- login: log this computer in to an account. See: man login

local shell = require("shell")
local auth = require("pk.auth")

local args, options = shell.parse(...)

local password, player = auth.readPassword("Password: ")
if not password then
  os.exit(1)
end
io.write("\n")
local name = args[1] or player
if not name then
  io.write("Account: ")
  name = io.read()
end

local permanent = not options.once
local account, reason = auth.login(name, password, permanent)
if not account then
  io.stderr:write("login: " .. auth.explain(reason) .. "\n")
  os.exit(1)
end
if permanent then
  print("Logged in as " .. account .. ". This computer and every program on it")
  print("count as " .. account .. " until: logout")
else
  print("Logged in as " .. account .. " for 5 minutes.")
end
