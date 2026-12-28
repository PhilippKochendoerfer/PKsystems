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

-- Stay logged in? Asked unless --once or --stay says it. Default: yes,
-- as most computers belong to one player.
local permanent
if options.once then
  permanent = false
elseif options.stay then
  permanent = true
else
  io.write("Stay logged in on this computer? [Y/n] ")
  local answer = io.read()
  if not answer then
    os.exit(1)
  end
  permanent = not answer:lower():match("^%s*n")
end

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
