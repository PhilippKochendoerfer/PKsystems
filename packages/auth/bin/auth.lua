-- auth: accounts for PKsystems. See: man auth
--
-- Not security (D6). Never use a real password.

local shell = require("shell")
local auth = require("pk.auth")

local args, options = shell.parse(...)
local command = args[1]

local function fail(text)
  io.stderr:write("auth: " .. text .. "\n")
  os.exit(1)
end

local function readNewPassword()
  local password, player = auth.readPassword("New password: ")
  if not password then
    os.exit(1)
  end
  io.write("\n")
  local again = auth.readPassword("Repeat it: ")
  io.write("\n")
  if again ~= password then
    fail("the passwords differ")
  end
  if password == "" then
    fail("empty password")
  end
  return password, player
end

-- Whether authd is enabled in /etc/rc.cfg.
local function enabled()
  local env = {}
  local chunk = loadfile("/etc/rc.cfg", "t", env)
  if chunk and pcall(chunk) then
    for _, name in ipairs(env.enabled or {}) do
      if name == "authd" then
        return true
      end
    end
  end
  return false
end

local server = require("pk.auth.server")

if command == "new" then
  print("Accounts rely on honesty, and the admin can read everything.")
  print("Never use a real password, one you use outside this game.")
  local password, player = readNewPassword()
  local name = args[2] or player
  if not name then
    io.write("Account name (your Minecraft name): ")
    name = io.read()
  end
  local created, reason = auth.new(name, password)
  if not created then
    fail(auth.explain(reason))
  end
  print("Created account " .. created .. ". Log in with: login")

elseif command == "serve" then
  local what = args[2]
  if what == "on" then
    if not enabled() then
      shell.execute("rc authd enable")
    end
    if not server.running then
      shell.execute("rc authd start")
    end
  elseif what == "off" then
    if server.running then
      shell.execute("rc authd stop")
    end
    if enabled() then
      shell.execute("rc authd disable")
    end
  elseif what ~= nil then
    fail("serve on | off")
  end
  local s = server.running
  print((s and ("runs as \"" .. s.name .. "\", " .. #s:list() .. " accounts") or "not running")
    .. "; " .. (enabled() and "starts at boot" or "does not start at boot"))

elseif command == "list" then
  local s = server.running
  if not s then
    fail("authd does not run on this computer")
  end
  for _, name in ipairs(s:list()) do
    local account = s.data.accounts[name]
    local count = 0
    for _ in pairs(account.addresses) do
      count = count + 1
    end
    print(string.format("%-16s %d trusted computer%s%s", name, count,
      count == 1 and "" or "s", account.checked and "" or ", not checked"))
  end

elseif command == "remove" or command == "reset" then
  local s = server.running
  if not s then
    fail("authd does not run on this computer")
  end
  if not args[2] then
    fail(command .. " ACCOUNT")
  end
  local ok, reason
  if command == "remove" then
    ok, reason = s:remove(args[2])
  else
    ok, reason = s:reset(args[2], (readNewPassword()))
  end
  if not ok then
    fail(auth.explain(reason))
  end
  print(command == "remove" and "Removed." or "New password set.")

elseif command == "server" then
  local found, reason, servers = auth.server()
  if found then
    print((found.name or "?") .. "  " .. found.address .. (found.here and "  (this computer)" or ""))
  elseif servers then
    for _, s in ipairs(servers) do
      print((s.name or "?") .. "  " .. s.address)
    end
    fail(auth.explain(reason))
  else
    fail(auth.explain(reason))
  end

else
  print("Usage: auth new [ACCOUNT]       create an account")
  print("       auth server              which auth server is used")
  print("       auth serve [on|off]      run the auth server here")
  print("       auth list                accounts (on the server)")
  print("       auth remove|reset ACCOUNT  (on the server)")
  print("       login, logout, whoami, passwd")
  print("See: man auth")
end
