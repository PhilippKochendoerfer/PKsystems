-- Tests of pk.auth.sha256 against known values (checked with Python hashlib, and
-- common test vectors). Run on the PC: python tools/net/net.py auth

local sha256 = require("pk.auth.sha256")

local function hex(s)
  return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local VECTORS = {
  { "", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" },
  { "abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" },
  { "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1" },
  { "The quick brown fox jumps over the lazy dog",
    "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592" },
  { ("a"):rep(1000),
    "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3" },
}

test("known values", function()
  for _, v in ipairs(VECTORS) do
    eq(hex(sha256.lua(v[1])), v[2], #v[1] .. " bytes")
  end
end)

test("lengths around the 64 byte block border", function()
  -- 55, 56 and 64 bytes need one or two blocks of padding
  eq(hex(sha256.lua(("x"):rep(55))), "d5e285683cd4efc02d021a5c62014694958901005d6f71e89e0989fac77e4072")
  eq(hex(sha256.lua(("x"):rep(56))), "04c26261370ee7541549d16dee320c723e3fd14671e66a099afe0a377c16888e")
  eq(hex(sha256.lua(("x"):rep(64))), "7ce100971f64e7001e8fe5a51973ecdfe1ced42befe7ee8d5fd6219506b5393c")
end)

test("without a data card, digest and hex use Lua", function()
  eq(#sha256.digest("abc"), 32)
  eq(sha256.hex("abc"), VECTORS[2][2])
end)
