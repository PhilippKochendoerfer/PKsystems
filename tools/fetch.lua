-- fetch: a tool for testing, not the package manager. Downloads packages
-- of this repository from GitHub onto an OpenComputers machine, file by
-- file as their package.cfg lists them. Needs an internet card.
--
--   fetch [--ref=<branch or tag>] <package>...
--   fetch ui counter ui-examples
--   fetch --ref=ui-v0.1.0 ui
--
-- It does not resolve dependencies, check versions or remove anything:
-- name every package you want. Existing files are overwritten.
-- After fetching a library, reboot: require keeps loaded libraries
-- until then.

local fs = require("filesystem")
local internet = require("internet")
local serialization = require("serialization")
local shell = require("shell")

local REPO = "https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/"

local args, options = shell.parse(...)
if #args == 0 then
  io.write("Usage: fetch [--ref=<branch or tag>] <package>...\n")
  return
end
local ref = options.ref or "main"

-- The whole body of url as a string, or nil and the reason.
local function get(url)
  local ok, result = pcall(function()
    local parts = {}
    for chunk in internet.request(url, nil, {["user-agent"] = "pk-fetch"}) do
      parts[#parts + 1] = chunk
    end
    return table.concat(parts)
  end)
  if ok then return result end
  return nil, tostring(result)
end

local function write(path, data)
  fs.makeDirectory(fs.path(path))
  local f, reason = io.open(path, "wb")
  if not f then return nil, reason end
  f:write(data)
  f:close()
  return true
end

local failed = 0
for _, name in ipairs(args) do
  local base = REPO .. ref .. "/packages/" .. name .. "/"
  io.write(name .. " (" .. ref .. ")\n")
  local text, reason = get(base .. "package.cfg")
  local cfg = text and serialization.unserialize(text)
  if type(cfg) ~= "table" or type(cfg.files) ~= "table" then
    io.stderr:write("  no package.cfg: " .. tostring(reason or "not a package") .. "\n")
    failed = failed + 1
  else
    for source, target in pairs(cfg.files) do
      local data, why = get(base .. source)
      local ok
      if data then ok, why = write(target, data) end
      if ok then
        io.write("  " .. target .. "\n")
      else
        io.stderr:write("  " .. target .. " failed: " .. tostring(why) .. "\n")
        failed = failed + 1
      end
    end
  end
end

if failed > 0 then
  io.stderr:write(failed .. " failed.\n")
else
  io.write("Done. Type reboot before using a new library.\n")
end
