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
--                         admins = { "alice" }, -- may change every name
--                         who = function(address, callback) ... end }
--   s:handle(sender, message, now, reply)
--
-- who(address, callback) asks the auth server whose computer sent a
-- message and calls callback(account) or callback(nil, why); it may call
-- back later (pk.auth.whoAsync), so register and remove answer through
-- reply.
--
-- Rules: only a domain (the last part: "amt" of "shop.amt") has an
-- owner, the account that registered it first; every subdomain of it
-- belongs to that owner, who alone may add, change or remove them.
-- Registering a subdomain of a free domain takes the domain too, as a
-- placeholder without an address. There are no reserved names: the
-- admin takes "pk" first. Admins (accounts) may change and remove every
-- name over the network; on this computer, server:add needs no account.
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
  s.data.names = s.data.names or {} -- name -> { address = ..., owner = account (domains) }
  s.save = options.save or function() end
  s.auth = options.auth
  s.who = options.who or function(_, callback) callback(nil, "noauth") end
  s:setAdmins(options.admins)
  return s
end

-- admins: a list of account names.
function server:setAdmins(admins)
  self.admins = {}
  for _, name in ipairs(admins or {}) do
    self.admins[name] = true
  end
end

-- The entry of a name: { address = ... or nil, owner = ... (domains
-- only) }, or nil.
function server:lookup(name)
  local stored = protocol.normalize(name)
  return stored and self.data.names[stored]
end

-- The owner of a name (stored form): the owner of its domain, or nil.
function server:owner(name)
  local domain = self.data.names[protocol.domain(name)]
  return domain and domain.owner
end

-- Whether `account` may give `name` (stored form) an address.
function server:allowed(account, name)
  if self.admins[account] then
    return true
  end
  local domain = self.data.names[protocol.domain(name)]
  if domain and domain.owner ~= account then
    return nil, "taken"
  end
  return true
end

-- Puts address at name, and makes sure its domain exists: a new domain
-- gets `owner` (a placeholder without address when name is below it).
local function put(self, name, address, owner)
  local key = protocol.domain(name)
  local domain = self.data.names[key]
  if not domain then
    domain = {}
    self.data.names[key] = domain
  end
  if owner ~= nil then
    domain.owner = owner
  end
  if name == key then
    domain.address = address
  else
    self.data.names[name] = { address = address }
  end
  self.save(self.data)
  return name
end

-- Gives name an address for account (see the rules). Returns the stored
-- name, or nil and why.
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
  local domain = self.data.names[protocol.domain(stored)]
  return put(self, stored, address:lower(), not domain and account or nil)
end

-- On this computer, by the admin: gives name an address, with no account
-- and no rules. With owner, its domain gets that owner; a new domain
-- without one has none (then only admins can change it over the
-- network). Returns the stored name, or nil and why.
function server:add(name, address, owner)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  if not protocol.isAddress(address) then
    return nil, "bad address"
  end
  return put(self, stored, address:lower(), owner)
end

-- On this computer, by the admin: makes owner (nil: none) the owner of
-- a domain; a missing one is held without address. Returns the domain,
-- or nil and why.
function server:setOwner(name, owner)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  if protocol.domain(stored) ~= stored then
    return nil, "not a domain"
  end
  local entry = self.data.names[stored] or {}
  entry.owner = owner
  self.data.names[stored] = entry
  self.save(self.data)
  return stored
end

-- Removes a name; a domain with all its subdomains. With account, only
-- the owner or an admin may; without, the admin on this computer.
-- Returns the stored name and how many names went, or nil and why.
function server:remove(name, account)
  local stored, why = protocol.normalize(name)
  if not stored then
    return nil, why
  end
  if not self.data.names[stored] then
    return nil, "unknown"
  end
  if account and self:owner(stored) ~= account and not self.admins[account] then
    return nil, "not owner"
  end
  local count = 0
  for other in pairs(self.data.names) do
    if other == stored or (stored == protocol.domain(stored)
        and other:sub(-#stored - 1) == "." .. stored) then
      self.data.names[other] = nil
      count = count + 1
    end
  end
  self.save(self.data)
  return stored, count
end

-- Sorted names, all or of one owner.
function server:list(owner)
  local names = {}
  for name in pairs(self.data.names) do
    if not owner or self:owner(name) == owner then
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
  if not entry.address then
    return { "err", "no address", self:owner(stored) }
  end
  return { "ok", entry.address, self:owner(stored) }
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

-- list, [account], [start] -> ok, names, next, account  /  err, why
local function listPart(self, account, start)
  local names = self:list(account)
  start = math.max(1, math.floor(tonumber(start) or 1))
  local lines = {}
  local last = math.min(#names, start + protocol.LIST_PART - 1)
  for i = start, last do
    local entry = self.data.names[names[i]]
    lines[#lines + 1] = names[i] .. " " .. (entry.address or "-")
  end
  return { "ok", table.concat(lines, "\n"), last < #names and last + 1 or nil, account }
end

function handlers.list(self, sender, m, now, reply)
  if type(m[1]) == "string" then
    return listPart(self, m[1]:lower(), m[2])
  end
  self:withAccount(sender, reply, function(account)
    return listPart(self, account, m[2])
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
