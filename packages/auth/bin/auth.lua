-- auth: accounts for PKsystems. See: man auth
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
  local where, text = auth.choose(at)
  if not where then
    fail(text)
  end
  print("Auth server: " .. auth.describe(where))
  print("Accounts rely on honesty, and the admin can read everything.")
  print("Never use a real password, one you use outside this game.")
  local password, player = readNewPassword()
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

elseif command == "serve" then
  local what = args[2]
  if what == "on" then
    if type(options.name) == "string" then
      -- the server's name, kept in /etc/pk/auth.cfg with the other settings
      local valid = options.name:match("^[a-z][a-z0-9%-]*$") and #options.name <= 32
      if not valid then
        fail("names use a-z, 0-9 and -, start with a letter, at most 32 characters")
      end
      local serialization = require("serialization")
      local config = {}
      local file = io.open(auth.CONFIG)
      if file then
        config = serialization.unserialize(file:read("*a")) or {}
        file:close()
      end
      config.name = options.name
      require("filesystem").makeDirectory(require("filesystem").path(auth.CONFIG))
      file = assert(io.open(auth.CONFIG, "w"))
      file:write(serialization.serialize(config))
      file:close()
      if server.running then
        shell.execute("rc authd stop") -- start reads the new name
      end
    end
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
  local found, text = auth.choose(at)
  if not found then
    fail(text)
  end
  print(auth.describe(found) .. "  " .. found.address)

else
  print("Usage: auth new [ACCOUNT]       create an account")
  print("       --at=NAME                which auth server, when several answer")
  print("       auth server              which auth server is used")
  print("       auth serve [on|off]      run the auth server here")
  print("       auth serve on --name=NAME   ... with this name (default pksystems)")
  print("       auth list                accounts (on the server)")
  print("       auth remove|reset ACCOUNT  (on the server)")
  print("       login, logout, whoami, passwd")
  print("See: man auth")
end
