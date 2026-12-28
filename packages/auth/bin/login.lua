-- login: log this computer in to an account. See: man login

local shell = require("shell")
local auth = require("pk.auth")

local args, options = shell.parse(...)
local at = type(options.at) == "string" and options.at or nil

local function fail(text)
  io.stderr:write("login: " .. text .. "\n")
  os.exit(1)
end

-- Always say where the password goes.
local server, why = auth.choose(at)
if not server then
  fail(why)
end
print("Auth server: " .. auth.describe(server))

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

local account, reason = auth.login(name, password, permanent, server.name)
if not account then
  fail(auth.explain(reason))
end
local where = " at " .. (server.name or "?")
if permanent then
  print("Logged in as " .. account .. where .. " until logout.")
  print("This computer and every program on it count as " .. account .. ".")
else
  print("Logged in as " .. account .. where .. " for 5 minutes.")
end
