-- dns: names for network cards. See: man dns
-- The dns server itself is in package dns-server.
--
-- Not security (D6).

local shell = require("shell")
local dns = require("pk.dns")

local args, options = shell.parse(...)
local command = args[1]
local at = type(options.at) == "string" and options.at or nil

local function fail(text)
  io.stderr:write("dns: " .. text .. "\n")
  os.exit(1)
end

local function where()
  local server, text = dns.choose(at)
  if not server then
    fail(text)
  end
  print("Dns server: " .. dns.describe(server))
  return server
end

-- register and remove need a login at the dns server's auth server:
-- offer it, then try once more.
local function withLogin(fn)
  local name, why, authName = fn()
  if not name and why == "denied" then
    print("This computer is not logged in at auth server " .. (authName or "(the only one)") .. ".")
    io.write("Log in now? [Y/n] ")
    local answer = io.read()
    if answer and not answer:lower():match("^%s*n") then
      shell.execute("login" .. (authName and (" --at=" .. authName) or ""))
      name, why = fn()
    end
  end
  if not name then
    fail(dns.explain(why))
  end
  return name
end

if command == "lookup" and args[2] then
  local server = where()
  local address, why, owner = dns.lookup(args[2], server.name)
  if not address then
    fail(dns.explain(why))
  end
  print(address .. (owner and ("  (" .. owner .. ")") or ""))

elseif command == "register" and args[2] then
  local server = where()
  local address = args[3]
  if address and not dns.isAddress(address) then
    fail("that is not a card address: " .. address)
  end
  local name = withLogin(function() return dns.register(args[2], address, server.name) end)
  print(name .. " -> " .. (address or dns.address()) .. " at " .. (server.name or "?"))

elseif command == "remove" and args[2] then
  local server = where()
  local name = withLogin(function() return dns.remove(args[2], server.name) end)
  print("Removed " .. name .. (name:find("%.") and "" or " and every name below it") .. " at " .. (server.name or "?"))

elseif command == "server" then
  where()

else
  print("Usage: dns lookup NAME               the card address of a name")
  print("       dns register NAME [ADDRESS]   give NAME to this computer (or ADDRESS)")
  print("       dns remove NAME")
  print("       dns server                    which dns server is used")
  print("       --at=NAME                     choose the dns server, when several answer")
  print("The dns server itself: dns-server (package dns-server). See: man dns")
end
