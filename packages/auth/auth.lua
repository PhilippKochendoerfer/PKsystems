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
local found = nil      -- { address = ..., name = ... }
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

-- The auth server to use: { address = ..., name = ... }, or nil and why.
-- In order: authd on this computer, `server` in /etc/pk/auth.cfg, the
-- one found before, the only one that answers (of name `realm` in the
-- config, if set).
function auth.server()
  local s = localServer()
  if s then
    return { address = auth.address(), name = s.name, here = true }
  end
  local config = readConfig()
  if config.server then
    return { address = config.server, name = config.realm }
  end
  if found then
    return found
  end
  local servers = auth.find(config.realm)
  if #servers == 0 then
    return nil, "noserver"
  end
  if #servers > 1 then
    return nil, "several", servers
  end
  found = servers[1]
  return found
end

-- Forget the server found before, e.g. after it stopped answering.
function auth.forget()
  found = nil
  whoCache = {}
end

-- ----------------------------------------------------------- requests

-- Sends a request and returns the answer as a list {op, args...},
-- or nil and why.
function auth.request(op, ...)
  local s = localServer()
  if s then
    local msg = table.pack(...)
    msg.op, msg.id = op, 0
    return s:handle(auth.address(), msg, computer.uptime())
  end
  local server, reason, servers = auth.server()
  if not server then
    return nil, reason, servers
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
  return answer
end

-- ok, value  ->  value (or true)  /  err, why  ->  nil, why
local function result(answer, reason)
  if not answer then
    return nil, reason
  end
  if answer[1] == "ok" then
    return answer[2] == nil and true or answer[2]
  end
  return nil, answer[2] or "error"
end

-- ----------------------------------------------------------- the API

-- Creates an account. Relies on honesty: the name is not checked.
function auth.new(name, password)
  return result(auth.request("new", name, password))
end

-- Logs this computer in. permanent: trusted until logout; otherwise
-- for protocol.GRANT seconds.
function auth.login(name, password, permanent)
  whoCache = {}
  return result(auth.request("login", name, password, permanent == true))
end

function auth.logout()
  whoCache = {}
  return result(auth.request("logout"))
end

function auth.passwd(old, new)
  return result(auth.request("passwd", old, new))
end

-- The account an address belongs to, or nil and why ("unknown" when
-- it belongs to no one). Answers are kept for protocol.WHO_TTL seconds.
function auth.who(address)
  local now = computer.uptime()
  local cached = whoCache[address]
  if cached and now < cached.ends then
    return cached.name
  end
  local name, reason = result(auth.request("who", address))
  if name then
    whoCache[address] = { name = name, ends = now + protocol.WHO_TTL }
  end
  return name, reason
end

-- The account this computer is logged in as, or nil.
function auth.whoami()
  whoCache[auth.address()] = nil
  return auth.who(auth.address())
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
  several = "several auth servers answer; set realm or server in " .. auth.CONFIG,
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

return auth
