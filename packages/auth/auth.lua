-- pk.auth: accounts for PKsystems, for every computer.
--
--   local auth = require("pk.auth")
--   auth.login("kochi42", "pw", true)   -- trust this computer until logout
--   auth.whoami()                       -- "kochi42" or nil
--   auth.who(address)                   -- whose computer is that?
--
-- Errors are nil and a reason: "noserver", "several", "timeout",
-- "wrong", "unknown", "denied", ...
--
-- Not security (D6): logging in trusts every program on this computer.
-- Never use a real password.

local component = require("component")
local computer = require("computer")
local event = require("event")
local protocol = require("pk.auth.protocol")

local auth = {}

auth.CONFIG = "/etc/pk/auth.cfg"

-- Kept until reboot: OpenOS shares loaded modules between programs
-- (read in OpenOS 1.8.9, lib/package.lua).
local found = {}       -- server name (or "") -> { address = ..., name = ... }
local whoCache = {}    -- address -> { name = ..., ends = time }

-- ----------------------------------------------------------- helpers

local function readConfig()
  local file = io.open(auth.CONFIG)
  if not file then
    return {}
  end
  local text = file:read("*a")
  file:close()
  return require("serialization").unserialize(text) or {}
end

local function modem()
  if component.isAvailable("modem") then
    return component.modem
  end
end

-- The address this computer sends from: its network card, or the
-- computer itself when there is none (then only a local server works).
function auth.address()
  local m = modem()
  return m and m.address or computer.address()
end

-- The server logic, when authd runs on this computer.
local function localServer()
  return require("pk.auth.server").running
end

local function withPort(m, fn)
  local opened = false
  if not m.isOpen(protocol.PORT) then
    opened = m.open(protocol.PORT)
  end
  local results = table.pack(pcall(fn))
  if opened then
    m.close(protocol.PORT)
  end
  if not results[1] then
    error(results[2], 0)
  end
  return table.unpack(results, 2, results.n)
end

-- ----------------------------------------------------------- finding

-- Every auth server that answers within the timeout, as a list of
-- { address = ..., name = ... }. With a name, only servers of that name.
function auth.find(name)
  local m = modem()
  if not m then
    return {}
  end
  return withPort(m, function()
    local id = protocol.newId()
    m.broadcast(protocol.PORT, protocol.encode("where", id, name))
    local servers, seen = {}, {}
    local deadline = computer.uptime() + protocol.TIMEOUT
    while true do
      local left = deadline - computer.uptime()
      if left <= 0 then
        break
      end
      local _, _, from, port, _, a, b, c, d, e, f, g, h = event.pull(left, "modem_message")
      if from and port == protocol.PORT then
        local msg = protocol.decode(a, b, c, d, e, f, g, h)
        if msg and msg.id == id and msg.op == "here" and not seen[from] then
          seen[from] = true
          servers[#servers + 1] = { address = from, name = msg[1] }
        end
      end
    end
    return servers
  end)
end

-- The auth server to use: { address = ..., name = ..., here = bool },
-- or nil and why ("noserver", "several" and the list of servers).
-- `at` picks a server by name. In order: authd on this computer (if
-- its name fits), `server` in /etc/pk/auth.cfg, the one found before,
-- the only one that answers (of name `at`, or `realm` in the config).
function auth.server(at)
  local config = readConfig()
  at = at or config.realm
  local s = localServer()
  if s and (at == nil or at == s.name) then
    return { address = auth.address(), name = s.name, here = true }
  end
  if config.server and (at == nil or at == config.realm) then
    return { address = config.server, name = config.realm }
  end
  local key = at or ""
  if found[key] then
    return found[key]
  end
  local servers = auth.find(at)
  if #servers == 0 then
    return nil, "noserver"
  end
  if #servers > 1 then
    return nil, "several", servers
  end
  found[key] = servers[1]
  if servers[1].name then
    found[servers[1].name] = servers[1]
  end
  return found[key]
end

-- Forget the servers found before, e.g. after one stopped answering.
function auth.forget()
  found = {}
  whoCache = {}
end

-- A short form of a server for showing: "pksystems (3f2a9c1e)".
function auth.describe(server)
  return (server.name or "?") .. " (" .. server.address:sub(1, 8)
    .. (server.here and ", this computer" or "") .. ")"
end

-- ----------------------------------------------------------- requests

-- Sends a request to the server `at` (nil: the default one) and returns
-- the answer as a list {op, args...} and the server, or nil and why.
function auth.request(at, op, ...)
  local server, reason, servers = auth.server(at)
  if not server then
    return nil, reason, servers
  end
  if server.here then
    local msg = table.pack(...)
    msg.op, msg.id = op, 0
    return localServer():handle(auth.address(), msg, computer.uptime()), server
  end
  local m = modem()
  if not m then
    return nil, "no network card"
  end
  local args = table.pack(...)
  local answer = withPort(m, function()
    local id = protocol.newId()
    m.send(server.address, protocol.PORT,
      protocol.encode(op, id, table.unpack(args, 1, args.n)))
    local deadline = computer.uptime() + protocol.TIMEOUT
    while true do
      local left = deadline - computer.uptime()
      if left <= 0 then
        return nil
      end
      local _, _, from, port, _, a, b, c, d, e, f, g, h = event.pull(left, "modem_message")
      if from == server.address and port == protocol.PORT then
        local msg = protocol.decode(a, b, c, d, e, f, g, h)
        if msg and msg.id == id then
          local list = { msg.op }
          for i = 1, msg.n do
            list[i + 1] = msg[i]
          end
          return list
        end
      end
    end
  end)
  if not answer then
    auth.forget()
    return nil, "timeout"
  end
  return answer, server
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
  local line = term.read(nil, nil, nil, "*")
  event.ignore("key_down", onKey)
  if not line then
    return nil
  end
  return (line:gsub("[\r\n]+$", "")), player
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
