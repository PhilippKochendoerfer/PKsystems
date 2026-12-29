-- pk.dns.server: the logic of a dns server.
--
-- No network, no files, no clock: everything comes in as arguments, so
-- the logic can be tested on the PC and used directly by programs on the
-- same computer. The rc service dnsd wraps it with the network card and
-- a file.
--
--   local s = server.new{ name = "pksystems", data = savedTable,
--                         save = function(data) ... end,
--                         auth = "amt",  -- the auth server it trusts (nil: the only one)
--                         who = function(address, callback) ... end }
--   s:handle(sender, message, now, reply)
--
-- who(address, callback) asks the auth server whose computer sent a
-- message and calls callback(account) or callback(nil, why); it may call
-- back later (pk.auth.whoAsync), so register and remove answer through
-- reply.
--
-- Rules: a name belongs to the account that registered it; only that
-- account may change or remove it. A name below another one ("shop.amt"
-- below "amt") needs the one above to be free or yours.
--
-- Not security (D6): this prevents mistakes, not players who want to get
-- around it.

local protocol = require("pk.dns.protocol")

local server = {}
server.__index = server

function server.new(options)
  local s = setmetatable({}, server)
  s.name = options.name or "pksystems"
  s.data = options.data or {}
  s.data.names = s.data.names or {} -- name -> { address = ..., owner = account }
  s.save = options.save or function() end
  s.auth = options.auth
  s.who = options.who or function(_, callback) callback(nil, "noauth") end
  return s
end

-- The entry of a name: { address, owner }, or nil.
function server:lookup(name)
  local stored = protocol.normalize(name)
  return stored and self.data.names[stored]
end

-- Whether `account` may give `name` (stored form) an address.
function server:allowed(account, name)
  local entry = self.data.names[name]
  if entry and entry.owner ~= account then
    return nil, "taken"
  end
  local above = protocol.parent(name)
  while above do
    local e = self.data.names[above]
    if e and e.owner ~= account then
      return nil, "above taken"
    end
    above = protocol.parent(above)
  end
  return true
end

-- Gives name an address, owned by account. Returns the stored name, or
-- nil and why.
function server:set(account, name, address)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  if not protocol.isAddress(address) then
    return nil, "bad address"
  end
  local good, reason = self:allowed(account, stored)
  if not good then
    return nil, reason
  end
  self.data.names[stored] = { address = address:lower(), owner = account }
  self.save(self.data)
  return stored
end

-- Removes a name. With account, only the owner may; without, the admin.
function server:remove(name, account)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  local entry = self.data.names[stored]
  if not entry then
    return nil, "unknown"
  end
  if account and entry.owner ~= account then
    return nil, "not owner"
  end
  self.data.names[stored] = nil
  self.save(self.data)
  return stored
end

-- Sorted names, all or of one owner.
function server:list(owner)
  local names = {}
  for name, entry in pairs(self.data.names) do
    if not owner or entry.owner == owner then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  return names
end

-- Calls fn(account) with the account of sender, or replies the reason
-- why there is none.
function server:withAccount(sender, reply, fn)
  self.who(sender, function(account, why)
    if account then
      return reply(fn(account))
    end
    if why == "unknown" then
      return reply({ "err", "denied", self.auth })
    end
    reply({ "err", "noauth", tostring(why) })
  end)
end

local handlers = {}

-- where, [server name] -> here, server name   (no answer for other names)
function handlers.where(self, sender, m)
  if m[1] == nil or m[1] == self.name then
    return { "here", self.name }
  end
end

-- lookup, name -> ok, address, owner  /  err, "unknown" or why
function handlers.lookup(self, sender, m)
  local stored, why = protocol.normalize(m[1])
  if not stored then
    return { "err", why }
  end
  local entry = self.data.names[stored]
  if not entry then
    return { "err", "unknown" }
  end
  return { "ok", entry.address, entry.owner }
end

-- register, name, [address] -> ok, name  /  err, why[, auth server]
function handlers.register(self, sender, m, now, reply)
  local stored, why = protocol.normalize(m[1])
  if not stored then
    return { "err", why }
  end
  local address = m[2] or sender
  self:withAccount(sender, reply, function(account)
    local name, reason = self:set(account, stored, address)
    if not name then
      return { "err", reason }
    end
    return { "ok", name }
  end)
end

-- remove, name -> ok, name  /  err, why[, auth server]
function handlers.remove(self, sender, m, now, reply)
  local stored, why = protocol.normalize(m[1])
  if not stored then
    return { "err", why }
  end
  self:withAccount(sender, reply, function(account)
    local name, reason = self:remove(stored, account)
    if not name then
      return { "err", reason }
    end
    return { "ok", name }
  end)
end

-- The answer to a decoded message from `sender`, as a list {op,
-- args...}; or nil, and the answer comes later through reply.
function server:handle(sender, message, now, reply)
  local handler = handlers[message.op]
  if not handler then
    return { "err", "unknown op" }
  end
  return handler(self, sender, message, now, reply or function() end)
end

return server
