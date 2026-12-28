-- pk.auth.sha256: SHA-256 of a string, as 32 bytes.
--
-- Uses the data card when there is one (`sha256` exists from tier 1 on,
-- read in OpenComputers master-MC1.12, server/component/DataCard.scala),
-- else computes it in Lua. The Lua version works in Lua 5.2 (bit32) and
-- Lua 5.3 (bit operators), the two versions an OpenComputers machine can
-- run (from knowledge, not looked up).
--
-- Only short strings are hashed (salt and password), so speed hardly
-- matters.

local sha256 = {}

-- 32 bit operations: bit32 in Lua 5.2, operators in Lua 5.3. The 5.3
-- code is compiled from a string, so Lua 5.2 never has to parse it.
local band, bor, bxor, bnot, rshift, lrotate
if _VERSION == "Lua 5.2" then
  band, bor, bxor, bnot = bit32.band, bit32.bor, bit32.bxor, bit32.bnot
  rshift, lrotate = bit32.rshift, bit32.lrotate
else
  band, bor, bxor, bnot, rshift, lrotate = load([[
    local M = 0xFFFFFFFF
    return
      function(a, b) return a & b end,
      function(a, b) return a | b end,
      function(a, b, c) return a ~ b ~ (c or 0) end,
      function(a) return ~a & M end,
      function(a, n) return (a & M) >> n end,
      function(a, n) a = a & M; return ((a << n) | (a >> (32 - n))) & M end
  ]])()
end

local function rrotate(a, n)
  return lrotate(a, 32 - n)
end

local function add(...)
  local sum = 0
  for i = 1, select("#", ...) do
    sum = sum + select(i, ...)
  end
  return sum % 0x100000000
end

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function u32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local function bytes(n)
  return string.char(math.floor(n / 0x1000000) % 256, math.floor(n / 0x10000) % 256,
    math.floor(n / 0x100) % 256, n % 256)
end

-- SHA-256 in Lua, FIPS 180-4.
function sha256.lua(message)
  local length = #message
  local bits = length * 8
  message = message .. "\128" .. ("\0"):rep((55 - length) % 64)
    .. bytes(math.floor(bits / 0x100000000)) .. bytes(bits % 0x100000000)

  local h = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
              0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
  local w = {}
  for chunk = 1, #message, 64 do
    for i = 1, 16 do
      w[i] = u32(message, chunk + (i - 1) * 4)
    end
    for i = 17, 64 do
      local x, y = w[i - 15], w[i - 2]
      local s0 = bxor(rrotate(x, 7), rrotate(x, 18), rshift(x, 3))
      local s1 = bxor(rrotate(y, 17), rrotate(y, 19), rshift(y, 10))
      w[i] = add(w[i - 16], s0, w[i - 7], s1)
    end
    local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
    for i = 1, 64 do
      local S1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
      local ch = bxor(band(e, f), band(bnot(e), g))
      local t1 = add(hh, S1, ch, K[i], w[i])
      local S0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
      local maj = bxor(band(a, b), band(a, c), band(b, c))
      local t2 = add(S0, maj)
      hh, g, f, e, d, c, b, a = g, f, e, add(d, t1), c, b, a, add(t1, t2)
    end
    h[1], h[2], h[3], h[4] = add(h[1], a), add(h[2], b), add(h[3], c), add(h[4], d)
    h[5], h[6], h[7], h[8] = add(h[5], e), add(h[6], f), add(h[7], g), add(h[8], hh)
  end

  local out = {}
  for i = 1, 8 do
    out[i] = bytes(h[i])
  end
  return table.concat(out)
end

-- The data card, if this computer has one.
local function card()
  local ok, component = pcall(require, "component")
  if ok and component.isAvailable and component.isAvailable("data") then
    return component.data
  end
end

-- SHA-256 of a string, as 32 bytes.
function sha256.digest(message)
  local data = card()
  if data then
    return data.sha256(message)
  end
  return sha256.lua(message)
end

-- The same as 64 lowercase hex digits, for storing in a file.
function sha256.hex(message)
  return (sha256.digest(message):gsub(".", function(c)
    return string.format("%02x", c:byte())
  end))
end

return sha256
