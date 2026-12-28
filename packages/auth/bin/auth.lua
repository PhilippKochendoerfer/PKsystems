-- auth: accounts for PKsystems, on every computer. See: man auth
-- The auth server itself is in package auth-server (auth-server).
--
-- Not security (D6). Never use a real password.

local shell = require("shell")
local auth = require("pk.auth")

local args, options = shell.parse(...)
local command = args[1]
local at = type(options.at) == "string" and options.at or nil

local function fail(text)
  io.stderr:write("auth: " .. text .. "\n")
  os.exit(1)
end

if command == "new" then
  local where, text = auth.choose(at)
  if not where then
    fail(text)
  end
  print("Auth server: " .. auth.describe(where))
  print("Accounts rely on honesty, and the admin can read everything.")
  print("Never use a real password, one you use outside this game.")
  local password, player = auth.readNewPassword()
  if not password then
    fail(player)
  end
  local name = args[2] or player
  if not name then
    io.write("Account name (your Minecraft name): ")
    name = io.read()
  end
  local created, reason = auth.new(name, password, where.name)
  if not created then
    fail(auth.explain(reason))
  end
  print("Created account " .. created .. " at " .. (where.name or "?") .. ". Log in with: login")

elseif command == "server" then
  local found, text = auth.choose(at)
  if not found then
    fail(text)
  end
  print(auth.describe(found) .. "  " .. found.address)

else
  print("Usage: auth new [ACCOUNT]     create an account")
  print("       auth server            which auth server is used")
  print("       --at=NAME              choose the auth server, when several answer")
  print("       login, logout, whoami, passwd")
  print("The auth server itself: auth-server (package auth-server).")
  print("See: man auth")
end
