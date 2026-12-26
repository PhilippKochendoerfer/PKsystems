-- pk: the package manager of PKsystems, stage 1 (#11).
--
--   pk install [--ref=<branch or tag>] [--from=<folder>] <package>...
--   pk list
--
-- install  reads the package's package.cfg (D15, D18), installs missing
--          dependencies first, then copies its files. Packages named on
--          the command line are installed again even if present;
--          dependencies that are already installed are kept. A kept
--          dependency that does not match the version asked for only
--          gives a warning (stage 2 will replace it).
--   --ref  branch or tag on GitHub, default "main"
--   --from a folder with one folder per package, like packages/ in the
--          repository; instead of GitHub
-- list     shows the installed packages and their versions.
--
-- What is installed is remembered in /etc/pk/installed.cfg: per package
-- its version and the files it wrote.

local fs = require("filesystem")
local serialization = require("serialization")
local shell = require("shell")

local REPO = "https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/"
local INSTALLED = "/etc/pk/installed.cfg"

---------------------------------------------------------------- files

local function readFile(path)
  local f, reason = io.open(path, "rb")
  if not f then return nil, reason end
  local data = f:read("*a")
  f:close()
  return data
end

local function writeFile(path, data)
  fs.makeDirectory(fs.path(path))
  local f, reason = io.open(path, "wb")
  if not f then return nil, reason end
  f:write(data)
  f:close()
  return true
end

-- The whole body of url, or nil and the reason.
local function download(url)
  local ok, internet = pcall(require, "internet")
  if not ok then return nil, "no internet library" end
  local done, result = pcall(function()
    local parts = {}
    for chunk in internet.request(url, nil, {["user-agent"] = "pk"}) do
      parts[#parts + 1] = chunk
    end
    return table.concat(parts)
  end)
  if done then return result end
  return nil, tostring(result)
end

---------------------------------------------------------------- source
-- Where packages come from: a function (package, path in the package) ->
-- contents of that file, or nil and the reason.

local function sourceOf(options)
  if options.from then
    local root = shell.resolve(options.from)
    return function(name, path)
      return readFile(fs.concat(root, name, path))
    end, root
  end
  local ref = options.ref or "main"
  return function(name, path)
    return download(REPO .. ref .. "/packages/" .. name .. "/" .. path)
  end, "GitHub " .. ref
end

---------------------------------------------------------------- versions (D16)

local function parse(v)
  local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.(%d+)$")
  if not a then return nil end
  return {tonumber(a), tonumber(b), tonumber(c)}
end

-- Does version have satisfy "at least want, below the next breaking
-- version"? While MAJOR is 0, MINOR is the breaking part.
local function satisfies(have, want)
  local h, w = parse(have), parse(want)
  if not h or not w then return false end
  if w[1] > 0 then
    if h[1] ~= w[1] then return false end
  elseif h[1] ~= 0 or h[2] ~= w[2] then
    return false
  end
  for i = 1, 3 do
    if h[i] ~= w[i] then return h[i] > w[i] end
  end
  return true
end

---------------------------------------------------------------- installed

local function loadInstalled()
  local text = readFile(INSTALLED)
  return text and serialization.unserialize(text) or {}
end

local function saveInstalled(installed)
  return writeFile(INSTALLED, serialization.serialize(installed))
end

---------------------------------------------------------------- install

local function install(name, get, installed, visiting, depth)
  local indent = string.rep("  ", depth)
  if visiting[name] then return true end        -- already done in this run
  visiting[name] = true

  local text, reason = get(name, "package.cfg")
  local cfg = text and serialization.unserialize(text)
  if type(cfg) ~= "table" or cfg.name ~= name then
    io.stderr:write(indent .. name .. ": no package.cfg (" .. tostring(reason or "not a package") .. ")\n")
    return false
  end
  io.write(indent .. name .. " " .. tostring(cfg.version) .. "\n")

  -- dependencies first
  for dep, want in pairs(cfg.depends or {}) do
    local have = installed[dep]
    if not have and visiting[dep] then
      io.stderr:write(indent .. name .. ": dependency loop with " .. dep .. "\n")
      return false
    elseif not have then
      if not install(dep, get, installed, visiting, depth + 1) then
        io.stderr:write(indent .. name .. ": dependency " .. dep .. " failed\n")
        return false
      end
      have = installed[dep]
    elseif not visiting[dep] then
      io.write(indent .. "  " .. dep .. " " .. have.version .. " (installed)\n")
    end
    if not satisfies(have.version, want) then
      io.stderr:write(indent .. "  warning: " .. name .. " wants " .. dep .. " " .. want
                      .. ", installed is " .. have.version .. "\n")
    end
  end

  -- then the files
  local written = {}
  for path, target in pairs(cfg.files or {}) do
    local data, why = get(name, path)
    local ok = false
    if data then ok, why = writeFile(target, data) end
    if not ok then
      io.stderr:write(indent .. "  " .. target .. " failed: " .. tostring(why) .. "\n")
      return false
    end
    written[#written + 1] = target
  end
  table.sort(written)
  installed[name] = {version = cfg.version, files = written}
  saveInstalled(installed)
  return true
end

---------------------------------------------------------------- commands

local args, options = shell.parse(...)
local command = table.remove(args, 1)

if command == "install" and #args > 0 then
  local get, from = sourceOf(options)
  io.write("from " .. from .. "\n")
  local installed = loadInstalled()
  local visiting, failed = {}, 0
  for _, name in ipairs(args) do
    if not install(name, get, installed, visiting, 0) then failed = failed + 1 end
  end
  if failed > 0 then
    io.stderr:write(failed .. " failed.\n")
  else
    io.write("Done. Type reboot before using a new or changed library.\n")
  end

elseif command == "list" then
  local installed = loadInstalled()
  local names = {}
  for name in pairs(installed) do names[#names + 1] = name end
  table.sort(names)
  if #names == 0 then io.write("nothing installed\n") end
  for _, name in ipairs(names) do
    io.write(name .. " " .. installed[name].version .. "\n")
  end

else
  io.write("Usage:\n"
    .. "  pk install [--ref=<branch or tag>] [--from=<folder>] <package>...\n"
    .. "  pk list\n")
end
