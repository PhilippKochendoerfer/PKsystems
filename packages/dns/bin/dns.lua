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

-- A first contact: show the full address to compare (e.g. with a sign
-- of the admin) and ask. A changed address: refuse, say how to go on.
local function where()
  local server, text, reason, servers = dns.choose(at)
  if not server and reason == "untrusted" then
    local s = servers[1]
    print("First contact with dns server " .. tostring(s.name) .. ":")
    print("  " .. s.address)
    print("Compare it with the address your admin shows. Anyone can run a")
    print("server of this name; trust only the right one.")
    io.write("Trust it? [y/N] ")
    local answer = io.read()
    if not (answer and answer:lower():match("^%s*y")) then
      fail("not trusted")
    end
    dns.trust(s.name, s.address)
    server, text = dns.choose(at)
  elseif not server and reason == "changed" then
    local s = servers[1]
    io.stderr:write("dns: WARNING: dns server " .. tostring(s.name) .. " answers from\n  " .. s.address
      .. "\nbut the trusted one is\n  " .. s.trusted .. "\n"
      .. "It may be a fake. If your admin moved it: dns trust " .. tostring(s.name) .. " " .. s.address .. "\n")
    os.exit(1)
  end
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

elseif command == "list" then
  local server = where()
  local names, owner
  if args[2] then
    local why
    names, why, owner = dns.list(args[2], server.name)
    if not names then
      fail(dns.explain(why))
    end
  else
    withLogin(function()
      local list, why, extra = dns.list(nil, server.name)
      if list then
        names, owner = list, extra
        return true
      end
      return nil, why, extra
    end)
  end
  if #names == 0 then
    print("No names of " .. tostring(owner) .. ".")
  end
  for _, n in ipairs(names) do
    print(string.format("%-24s %s", n.name, n.address or "(no address)"))
  end

elseif command == "server" then
  where()

elseif command == "trust" then
  if options.remove and args[2] then
    dns.trust(args[2], nil)
    print("No longer trusted: " .. args[2])
  elseif args[2] and args[3] then
    local good, why = dns.trust(args[2], args[3])
    if not good then
      fail(dns.explain(why))
    end
    print("Trusted " .. args[2] .. " = " .. args[3]:lower())
  elseif args[2] then
    fail("dns trust NAME ADDRESS")
  else
    local list = dns.trusted()
    local any = false
    for name, address in pairs(list) do
      print(name .. "  " .. address)
      any = true
    end
    if not any then
      print("No dns server trusted yet; the first contact asks.")
    end
  end

else
  print("Usage: dns lookup NAME               the card address of a name")
  print("       dns register NAME [ADDRESS]   give NAME to this computer (or ADDRESS)")
  print("       dns remove NAME")
  print("       dns list [ACCOUNT]            your names, or those of ACCOUNT")
  print("       dns server                    which dns server is used")
  print("       dns trust [NAME ADDRESS]      trust a dns server (e.g. from a sign)")
  print("       dns trust --remove NAME")
  print("       --at=NAME                     choose the dns server, when several answer")
  print("The dns server itself: dns-server (package dns-server). See: man dns")
end
