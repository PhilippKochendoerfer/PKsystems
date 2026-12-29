-- pk.auth.server: the logic of an auth server ("the office").
--
-- No network, no files, no clock: everything comes in as arguments, so
-- the logic can be tested on the PC and used directly by a service on
-- the same computer (`auth = "local"`). The rc service wraps it with the
-- network card and a file.
--
--   local s = server.new{ name = "pksystems", data = savedTable,
--                         random = function(n) ... end, -- n random bytes
--                         hash = sha256.hex,
--                         save = function(data) ... end }
--   s:create("Kochi42", "pw")          on site: name from key_down
--   s:handle(sender, message, now)     a decoded network message
--   s:who(address, now)                "who is address X?"
--
-- Not security (D6): this prevents mistakes, not players who want to get
-- around it.

local protocol = require("pk.auth.protocol")

local server = {}
server.__index = server

local function hex(bytes)
  return (bytes:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

function server.new(options)
  local s = setmetatable({}, server)
  s.name = options.name or "pksystems"
  s.data = options.data or {}
  s.data.accounts = s.data.accounts or {}
  s.random = options.random
  s.hash = options.hash
  s.save = options.save or function() end
  -- Version 1: accounts from any computer, relying on honesty (D6);
  -- create = "onsite" allows them only on this computer.
  s.create_anywhere = options.create ~= "onsite"
  s.grants = {}   -- address -> { account = name, ends = time }, memory only
  s.trusted = {}  -- address -> account name, built from data
  for name, account in pairs(s.data.accounts) do
    for address in pairs(account.addresses) do
      s.trusted[address] = name
    end
  end
  return s
end

function server:passwordHash(salt, password)
  return self.hash(salt .. password)
end

function server:checkPassword(account, password)
  return type(password) == "string" and account.hash ~= nil
    and self:passwordHash(account.salt, password) == account.hash
end

function server:setPassword(account, password)
  account.salt = hex(self.random(16))
  account.hash = self:passwordHash(account.salt, password)
end

-- An address belongs to at most one account: trusting it for one
-- removes it from any other.
function server:trust(address, name)
  local before = self.trusted[address]
  if before and self.data.accounts[before] then
    self.data.accounts[before].addresses[address] = nil
  end
  self.trusted[address] = name
  self.data.accounts[name].addresses[address] = true
end

function server:untrust(address)
  local name = self.trusted[address]
  if name and self.data.accounts[name] then
    self.data.accounts[name].addresses[address] = nil
  end
  self.trusted[address] = nil
end

-- ----------------------------------------------------------- on site

-- Creates an account. On site the player name comes from the game
-- (key_down of the auth computer's own keyboard); `checked` says so.
-- Returns the stored name, or nil and why.
function server:create(player, password, checked)
  local name, reason = protocol.normalize(player)
  if not name then
    return nil, reason
  end
  if self.data.accounts[name] then
    return nil, "exists"
  end
  local good, why = protocol.checkPassword(password)
  if not good then
    return nil, why
  end
  local account = { addresses = {}, checked = checked ~= false }
  self.data.accounts[name] = account
  self:setPassword(account, password)
  self.save(self.data)
  return name
end

-- Admin: removes an account and everything that pointed to it.
function server:remove(player)
  local name = protocol.normalize(player)
  local account = name and self.data.accounts[name]
  if not account then
    return nil, "unknown"
  end
  for address in pairs(account.addresses) do
    self.trusted[address] = nil
  end
  for address, grant in pairs(self.grants) do
    if grant.account == name then
      self.grants[address] = nil
    end
  end
  self.data.accounts[name] = nil
  self.save(self.data)
  return true
end

-- Admin, or a player on site who forgot the password.
function server:reset(player, password)
  local name = protocol.normalize(player)
  local account = name and self.data.accounts[name]
  if not account then
    return nil, "unknown"
  end
  local good, why = protocol.checkPassword(password)
  if not good then
    return nil, why
  end
  self:setPassword(account, password)
  self.save(self.data)
  return true
end

-- Sorted names of all accounts.
function server:list()
  local names = {}
  for name in pairs(self.data.accounts) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

-- ----------------------------------------------------------- questions

-- The account an address belongs to right now, or nil.
-- A grant that has not ended first (it covers permanent trust for its
-- time, e.g. Bob for 5 minutes at Alice's computer), then permanent
-- trust.
function server:who(address, now)
  local grant = self.grants[address]
  if grant then
    if now < grant.ends then
      return grant.account
    end
    self.grants[address] = nil
  end
  return self.trusted[address]
end

-- ----------------------------------------------------------- network

local handlers = {}

-- where, [server name] -> here, server name   (no answer for other names)
function handlers.where(self, sender, m)
  if m[1] == nil or m[1] == self.name then
    return { "here", self.name }
  end
end

-- who, address -> ok, account   /  err, "unknown"
function handlers.who(self, sender, m, now)
  if type(m[1]) ~= "string" then
    return { "err", "malformed" }
  end
  local name = self:who(m[1], now)
  if name then
    return { "ok", name }
  end
  return { "err", "unknown" }
end

-- account, name -> ok, account  /  err, "unknown"
-- Whether an account exists, e.g. to warn about a typo; login tells
-- the same with "unknown".
function handlers.account(self, sender, m)
  local name = protocol.normalize(m[1])
  if name and self.data.accounts[name] then
    return { "ok", name }
  end
  return { "err", "unknown" }
end

-- login, account, password, permanent -> ok, account  /  err, why
function handlers.login(self, sender, m, now)
  local name = protocol.normalize(m[1])
  local account = name and self.data.accounts[name]
  if not account then
    return { "err", "unknown" }
  end
  if not self:checkPassword(account, m[2]) then
    return { "err", "wrong" }
  end
  if m[3] == true then
    self.grants[sender] = nil
    self:trust(sender, name)
    self.save(self.data)
  else
    -- covers permanent trust for its time, does not remove it
    self.grants[sender] = { account = name, ends = now + protocol.GRANT }
  end
  return { "ok", name }
end

-- logout -> ok, account that was logged out (nil: none)
-- Ends a grant if there is one (Bob leaves Alice's computer, which is
-- Alice's again); otherwise ends permanent trust.
function handlers.logout(self, sender, m, now)
  local grant = self.grants[sender]
  if grant and now < grant.ends then
    self.grants[sender] = nil
    return { "ok", grant.account }
  end
  self.grants[sender] = nil
  local name = self.trusted[sender]
  if name then
    self:untrust(sender)
    self.save(self.data)
  end
  return { "ok", name }
end

-- passwd, old password, new password -> ok  /  err, why
-- For the account the sender address belongs to.
function handlers.passwd(self, sender, m, now)
  local name = self:who(sender, now)
  if not name then
    return { "err", "denied" }
  end
  local account = self.data.accounts[name]
  if not self:checkPassword(account, m[1]) then
    return { "err", "wrong" }
  end
  local good, why = protocol.checkPassword(m[2])
  if not good then
    return { "err", why }
  end
  self:setPassword(account, m[2])
  self.save(self.data)
  return { "ok" }
end

-- new, account, password -> ok, account  /  err, why
-- Refused with create = "onsite". The name is the one the client sends:
-- it relies on honesty.
function handlers.new(self, sender, m)
  if not self.create_anywhere then
    return { "err", "on site only" }
  end
  local name, reason = self:create(m[1], m[2], false)
  if not name then
    return { "err", reason }
  end
  return { "ok", name }
end

-- The answer to a decoded message from `sender`, as a list of parts
-- {op, args...}, or nil for no answer.
function server:handle(sender, message, now)
  local handler = handlers[message.op]
  if not handler then
    return { "err", "unknown op" }
  end
  return handler(self, sender, message, now)
end

return server
