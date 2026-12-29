-- pk.auth: accounts for PKsystems, for every computer.
--
--   local auth = require("pk.auth")
--   auth.login("kochi42", "pw", true)   -- trust this computer until logout
--   auth.whoami()                       -- "kochi42" or nil
--   auth.who(address)                   -- whose computer is that?
--   auth.whoAsync(address, at, fn)      -- the same, without waiting
--
-- Errors are nil and a reason: "noserver", "several", "timeout",
-- "wrong", "unknown", "denied", ...
--
-- Not security (D6): logging in trusts every program on this computer.
-- Never use a real password.

local computer = require("computer")
local event = require("event")
local net = require("pk.net")
local protocol = require("pk.auth.protocol")

local auth = {}

auth.CONFIG = "/etc/pk/auth.cfg"

-- The server logic, when authd runs on this computer (package
-- auth-server). Not required here: a client does not have it.
local function localServer()
  local server = package.loaded["pk.auth.server"]
  return type(server) == "table" and server.running or nil
end

local client = net.client(protocol, { config = auth.CONFIG, here = localServer })

-- Kept until reboot: OpenOS shares loaded modules between programs
-- (read in OpenOS 1.8.9, lib/package.lua).
local whoCache = {}    -- (at or "") .. "|" .. address -> { name, server, ends }

auth.address = net.address
auth.describe = net.describe

-- Every auth server that answers, as a list of { address, name }.
function auth.find(name)
  return client:find(name)
end

-- The auth server to use: { address = ..., name = ..., here = bool },
-- or nil and why ("noserver"; "several" and the list of servers).
-- `at` picks a server by name; see pk.net.
function auth.server(at)
  return client:server(at)
end

-- Forget the servers found before, e.g. after one stopped answering.
function auth.forget()
  client:forget()
  whoCache = {}
end

-- Sends a request; see pk.net.
function auth.request(at, op, ...)
  local answer, server, servers = client:request(at, op, ...)
  if not answer and server == "timeout" then
    whoCache = {}
  end
  return answer, server, servers
end

-- ok, value  ->  value (or true), server  /  err, why  ->  nil, why
local function result(answer, reason, servers)
  if not answer then
    return nil, reason, servers
  end
  if answer[1] == "ok" then
    return answer[2] == nil and true or answer[2], reason
  end
  return nil, answer[2] or "error"
end

-- ----------------------------------------------------------- the API
--
-- Every function takes `at` last: the name of the auth server, nil for
-- the default one. On success the second result is the server that
-- answered, so a program can show where it logged in. Nothing here asks
-- or prints anything: it works in programs without a shell.

-- Creates an account. Over the network it relies on honesty: the name
-- is not checked. On the server itself it is created directly, marked
-- checked, also when the server allows accounts only there
-- (create = "onsite").
function auth.new(name, password, at)
  local server, reason, servers = auth.server(at)
  if not server then
    return nil, reason, servers
  end
  if server.here then
    local created, why = localServer():create(name, password, true)
    if not created then
      return nil, why
    end
    return created, server
  end
  return result(auth.request(at, "new", name, password))
end

-- Logs this computer in. permanent: trusted until logout; otherwise
-- for protocol.GRANT seconds.
function auth.login(name, password, permanent, at)
  whoCache = {}
  return result(auth.request(at, "login", name, password, permanent == true))
end

function auth.logout(at)
  whoCache = {}
  return result(auth.request(at, "logout"))
end

function auth.passwd(old, new, at)
  return result(auth.request(at, "passwd", old, new))
end

-- The account an address belongs to, or nil and why ("unknown" when
-- it belongs to no one). Answers are kept for protocol.WHO_TTL seconds.
function auth.who(address, at)
  local now = computer.uptime()
  local key = (at or "") .. "|" .. address
  local cached = whoCache[key]
  if cached and now < cached.ends then
    return cached.name, cached.server
  end
  local name, server = result(auth.request(at, "who", address))
  if name then
    whoCache[key] = { name = name, server = server, ends = now + protocol.WHO_TTL }
  end
  return name, server
end

-- As who, but returns at once and calls callback(account, server) or
-- callback(nil, why) later: for services that must not wait, such as
-- dns asking who sent a message (see pk.net requestAsync).
function auth.whoAsync(address, at, callback)
  local key = (at or "") .. "|" .. address
  local cached = whoCache[key]
  if cached and computer.uptime() < cached.ends then
    return callback(cached.name, cached.server)
  end
  client:requestAsync(at, function(answer, reason, servers)
    local name, server = result(answer, reason, servers)
    if name then
      whoCache[key] = { name = name, server = server, ends = computer.uptime() + protocol.WHO_TTL }
    end
    callback(name, server)
  end, "who", address)
end

-- Whether an account exists: its stored name and the server, or nil
-- and why ("unknown": no such account).
function auth.exists(name, at)
  return result(auth.request(at, "account", name))
end

-- The account this computer is logged in as, and the server; or nil.
function auth.whoami(at)
  whoCache[(at or "") .. "|" .. auth.address()] = nil
  return auth.who(auth.address(), at)
end

-- ----------------------------------------------------------- input

-- Reads a password without showing it. Also returns the player who
-- pressed Enter: OpenComputers puts the player name into key_down
-- (`inputUsername`, read in OpenComputers master-MC1.12,
-- server/component/Keyboard.scala); nil when the server turned it off.
-- Returns nil when cancelled with Ctrl+C.
function auth.readPassword(prompt)
  local term = require("term")
  local player
  local function onKey(_, _, _, code, name)
    if code == 0x1C and name then
      player = name
    end
  end
  event.listen("key_down", onKey)
  io.write(prompt)
  -- A "*" for every character but the Enter: OpenOS turns a string
  -- pwchar into gsub(".", pwchar), which would star the line break too
  -- (read in OpenOS 1.8.9, lib/term.lua).
  local line = term.read(nil, nil, nil, function(text)
    return (text:gsub("[^\n]", "*"))
  end)
  event.ignore("key_down", onKey)
  -- term.read leaves its cursor (with "*") in tty.window.cursor, and the
  -- next io.read would reuse it; OpenOS bin/sh.lua resets it the same way
  -- (read in OpenOS 1.8.9, lib/tty.lua).
  require("tty").window.cursor = nil
  if not line then
    return nil
  end
  return (line:gsub("[\r\n]+$", "")), player
end

-- Reads a new password twice, and asks again while it breaks the rule
-- or the two differ. Returns it and the player who pressed Enter, or
-- nil and "cancelled" (Ctrl+D, Ctrl+C).
function auth.readNewPassword()
  while true do
    local password, player = auth.readPassword("New password: ")
    if not password then
      return nil, "cancelled"
    end
    local good, why = protocol.checkPassword(password)
    if not good then
      print(auth.explain(why) .. ", try again")
    else
      local again = auth.readPassword("Repeat it: ")
      if not again then
        return nil, "cancelled"
      end
      if again == password then
        return password, player
      end
      print("the passwords differ, try again")
    end
  end
end

-- A text for a reason from the server.
local REASONS = {
  noserver = "no auth server answers",
  several = "several auth servers answer; choose one with --at=NAME",
  timeout = "the auth server does not answer",
  wrong = "wrong password",
  unknown = "unknown account",
  denied = "not logged in",
  exists = "this account exists already",
  ["short password"] = "passwords have at least " .. protocol.MIN_PASSWORD .. " characters",
  ["on site only"] = "accounts can only be created at the auth server",
}

function auth.explain(reason)
  return REASONS[reason] or tostring(reason)
end

-- For commands: the server to use, or nil and a text that also lists
-- the servers when several answer.
function auth.choose(at)
  local server, reason, servers = auth.server(at)
  if server then
    return server
  end
  local text = auth.explain(reason)
  for _, s in ipairs(servers or {}) do
    text = text .. "\n  --at=" .. tostring(s.name) .. "   " .. auth.describe(s)
  end
  return nil, text
end

return auth
