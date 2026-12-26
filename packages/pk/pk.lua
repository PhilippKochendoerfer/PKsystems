-- pk: the package manager of PKsystems (#11).
--
--   pk install [--ref=<branch or tag>] [--from=<folder>] [<package>[@<version>]...]
--   pk uninstall [--deps] [--force] [--yes] <package>...
--   pk pack [--installer] [--github] [--ref=...] [--from=...] <target> <package>[@<version>]...
--   pk list
--
-- install    reads the package's package.cfg (D15, D18), installs missing
--            dependencies first, then copies its files. Packages named on
--            the command line are installed again even if present;
--            dependencies that are already installed are kept. A kept
--            dependency that does not match the version asked for only
--            gives a warning.
--            Without packages and with --from=<packed disk> it installs
--            everything on the disk, but keeps packages that are
--            installed in the same or a newer version.
-- uninstall  deletes the files of each package. Refuses if another
--            installed package depends on it, unless --force. With --deps
--            it offers to remove dependencies that nothing needs any more
--            (installed only as a dependency, "auto"), in a checkbox menu.
--            --yes removes without asking.
-- pack       writes packages with all their dependencies to <target> (a
--            disk) in the installed layout: OpenOS `install` copies it as
--            it is. By default from what is installed here; --ref or
--            --from take them from GitHub or a folder instead.
--            --installer also puts pk on the disk as installer, so that
--            `install` runs pk (version checks, no overwriting of newer
--            versions). pk itself is installed only if it is packed too.
-- list       shows the installed packages and their versions.
--
-- Sources for install and pack:
--   GitHub tags default for install (--github for pack): each package
--               from a tag <package>-v<version>; name@version picks
--               one, else the newest, for dependencies the newest that
--               fits (D16)
--   --ref       everything from one branch or tag on GitHub
--   --from      either a folder with one folder per package, like
--               packages/ in the repository, or a packed disk (it has
--               etc/pk/installed/)
--
-- What is installed is kept per package in /etc/pk/installed/<name>.cfg:
-- version, description, depends, the files it wrote, and auto = true if
-- it came only as a dependency. One file per package, so that copying a
-- packed disk adds entries without overwriting others.

local event = require("event")
local fs = require("filesystem")
local keys = require("keyboard").keys
local serialization = require("serialization")
local shell = require("shell")
local term = require("term")

local REPO = "https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/"
local API = "https://api.github.com/repos/PhilippKochendoerfer/PKsystems/git/matching-refs/tags/"
local RECORDS = "/etc/pk/installed/"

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

local function readTable(path)
  local text, reason = readFile(path)
  if not text then return nil, reason end
  local t = serialization.unserialize(text)
  if type(t) ~= "table" then return nil, "not a table" end
  return t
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

local function sortedKeys(t)
  local list = {}
  for k in pairs(t) do list[#list + 1] = k end
  table.sort(list)
  return list
end

---------------------------------------------------------------- versions (D16)

local function parse(v)
  local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.(%d+)$")
  if not a then return nil end
  return {tonumber(a), tonumber(b), tonumber(c)}
end

-- -1, 0 or 1; nil if one is not a version.
local function compare(a, b)
  local x, y = parse(a), parse(b)
  if not x or not y then return nil end
  for i = 1, 3 do
    if x[i] ~= y[i] then return x[i] < y[i] and -1 or 1 end
  end
  return 0
end

-- Does have satisfy "at least want, below the next breaking version"?
-- While MAJOR is 0, MINOR is the breaking part.
local function satisfies(have, want)
  local h, w = parse(have), parse(want)
  if not h or not w then return false end
  if w[1] > 0 then
    if h[1] ~= w[1] then return false end
  elseif h[1] ~= 0 or h[2] ~= w[2] then
    return false
  end
  return compare(have, want) >= 0
end

---------------------------------------------------------------- records
-- A record: {name, version, description, depends, files = {targets},
-- auto = true or nil}. Kept in <root>/etc/pk/installed/<name>.cfg.

local function loadRecords(root)
  local dir = fs.concat(root, RECORDS)
  local records = {}
  if fs.isDirectory(dir) then
    for file in fs.list(dir) do
      local name = file:match("^(.+)%.cfg$")
      local record = name and readTable(fs.concat(dir, file))
      if record then records[name] = record end
    end
  end
  return records
end

local function saveRecord(root, record)
  return writeFile(fs.concat(root, RECORDS, record.name .. ".cfg"),
                   serialization.serialize(record))
end

---------------------------------------------------------------- sources
-- A source has
--   package(name) -> {name, version, description, depends,
--                     files = {key -> target}}, or nil and the reason
--   read(name, key) -> contents of that file, or nil and the reason
--   names() -> all packages it holds (only packed disks; else nil)
--   label

local function parseCfg(name, text, reason)
  local cfg = text and serialization.unserialize(text)
  if type(cfg) ~= "table" or cfg.name ~= name then
    return nil, tostring(reason or "not a package")
  end
  return cfg
end

-- The repository layout: <package>/package.cfg and the files beside it.
local function repoSource(get, label)
  return {
    label = label,
    package = function(name) return parseCfg(name, get(name, "package.cfg")) end,
    read = get,
  }
end

-- GitHub, each package from one of its tags <package>-v<version>: the
-- version asked for exactly, else the newest that fits the version
-- asked for (D16), else the newest. A dependency without a fitting tag
-- is taken from where the package that needs it came from.
local function tagSource()
  local refOf, cache = {}, {}

  -- The versions that have a tag, newest first; or nil and the reason.
  local function tagged(name)
    if not cache[name] then
      local body, reason = download(API .. name .. "-v")
      if not body then return nil, reason end
      if not body:match("^%s*%[") then        -- e.g. the rate limit
        return nil, body:match('"message"%s*:%s*"([^"]*)"') or "unexpected answer"
      end
      local list = {}
      local pattern = '"refs/tags/' .. (name:gsub("%p", "%%%0")) .. '%-v(%d+%.%d+%.%d+)"'
      for version in body:gmatch(pattern) do list[#list + 1] = version end
      table.sort(list, function(a, b) return compare(a, b) > 0 end)
      cache[name] = list
    end
    return cache[name]
  end

  local function get(name, path)
    return download(REPO .. refOf[name] .. "/packages/" .. name .. "/" .. path)
  end

  return {
    label = "GitHub, tested versions (tags)",
    read = get,
    package = function(name, want, exact, parent)
      local ref
      if exact then
        ref = name .. "-v" .. want
      else
        local list, reason = tagged(name)
        if not list then return nil, "no list of tags: " .. tostring(reason) end
        for _, version in ipairs(list) do
          if not want or satisfies(version, want) then
            ref = name .. "-v" .. version
            break
          end
        end
        if not ref and parent and refOf[parent] then
          ref = refOf[parent]
          io.stderr:write("  warning: no tag of " .. name .. " fits " .. tostring(want)
                          .. "; taking it from " .. ref .. "\n")
        elseif not ref then
          return nil, want and ("no tag fits " .. want) or "no tested version (tag); try --ref=main"
        end
      end
      refOf[name] = ref
      local cfg, reason = parseCfg(name, get(name, "package.cfg"))
      if cfg and exact and cfg.version ~= want then
        io.stderr:write("  warning: tag " .. ref .. " holds version " .. tostring(cfg.version) .. "\n")
      end
      return cfg, reason
    end,
  }
end

-- The installed layout: files at their targets below root, records in
-- root/etc/pk/installed/. A packed disk, or this computer with root "/".
local function installedSource(root, label)
  local records = loadRecords(root)
  return {
    label = label,
    package = function(name)
      local record = records[name]
      if not record then return nil, "not there" end
      local files = {}
      for _, target in ipairs(record.files or {}) do files[target] = target end
      return {name = name, version = record.version, description = record.description,
              depends = record.depends or {}, files = files}
    end,
    read = function(_, target) return readFile(fs.concat(root, target)) end,
    names = function() return sortedKeys(records) end,
  }
end

-- default: "tags" (GitHub tags) or "here" (this computer). specs ask for
-- a version (name@version): that needs GitHub tags. nil and the reason
-- if that does not fit.
local function sourceOf(options, default, specs)
  local versioned = false
  for _, spec in ipairs(specs) do
    if spec.version then versioned = true end
  end
  if versioned and (options.from or options.ref) then
    return nil, "name@version takes the version from GitHub tags; leave out --from and --ref"
  end
  if options.from then
    local root = shell.resolve(options.from)
    if fs.isDirectory(fs.concat(root, RECORDS)) then
      return installedSource(root, root)
    end
    return repoSource(function(name, path)
      return readFile(fs.concat(root, name, path))
    end, root)
  end
  if options.ref then
    local ref = options.ref
    return repoSource(function(name, path)
      return download(REPO .. ref .. "/packages/" .. name .. "/" .. path)
    end, "GitHub " .. ref)
  end
  if default == "here" and not versioned and not options.github then
    return installedSource("/", "this computer")
  end
  return tagSource()
end

-- "counter@0.1.0" -> {name = "counter", version = "0.1.0"}
local function parseSpecs(list)
  local specs = {}
  for _, arg in ipairs(list) do
    local name, version = arg:match("^([^@]+)@(.+)$")
    if version and not parse(version) then return nil, arg .. ": not a version" end
    specs[#specs + 1] = {name = name or arg, version = version}
  end
  return specs
end

---------------------------------------------------------------- copying

-- Collects name and its dependencies from source, dependencies first.
-- order is a list of package tables; seen maps names to them. kept(name)
-- may give an installed record to use instead of asking the source; it
-- is marked kept = true. want, exact and parent go to source.package:
-- the version asked for, whether exactly, and who needs the package.
local function collect(name, source, order, seen, path, kept, want, exact, parent)
  if seen[name] then return true end
  if path[name] then
    io.stderr:write(name .. ": dependency loop\n")
    return false
  end
  local have = kept and kept(name)
  if have then
    seen[name] = {name = name, version = have.version, depends = {}, kept = true}
    order[#order + 1] = seen[name]
    return true
  end
  path[name] = true
  local cfg, reason = source.package(name, want, exact, parent)
  if not cfg then
    io.stderr:write(name .. ": no package (" .. tostring(reason) .. ")\n")
    return false
  end
  for _, dep in ipairs(sortedKeys(cfg.depends or {})) do
    if not collect(dep, source, order, seen, path, kept, cfg.depends[dep], false, name) then
      io.stderr:write(name .. ": dependency " .. dep .. " failed\n")
      return false
    end
  end
  path[name] = nil
  seen[name] = cfg
  order[#order + 1] = cfg
  return true
end

-- Copies the files of cfg from source below root and writes its record.
local function copy(cfg, source, root, auto)
  local written = {}
  for key, target in pairs(cfg.files or {}) do
    local data, why = source.read(cfg.name, key)
    local ok = false
    if data then ok, why = writeFile(fs.concat(root, target), data) end
    if not ok then
      io.stderr:write("  " .. target .. " failed: " .. tostring(why) .. "\n")
      return false
    end
    written[#written + 1] = target
  end
  table.sort(written)
  return saveRecord(root, {name = cfg.name, version = cfg.version,
                           description = cfg.description, depends = cfg.depends or {},
                           files = written, auto = auto or nil})
end

---------------------------------------------------------------- install

-- wanted: the packages named, as specs {name, version}; keepNewer: skip
-- a named package that is installed in the same or a newer version.
-- autoOf(name) says whether a named package counts as installed only as
-- a dependency.
local function install(source, wanted, keepNewer, autoOf)
  local installed = loadRecords("/")
  local named = {}
  for _, spec in ipairs(wanted) do named[spec.name] = true end
  -- installed dependencies are kept and not asked for again
  local function kept(name)
    return not named[name] and installed[name]
  end
  local order, seen, failed = {}, {}, 0
  for _, spec in ipairs(wanted) do
    if not collect(spec.name, source, order, seen, {}, kept, spec.version, spec.version ~= nil) then
      failed = failed + 1
    end
  end

  local final = {}   -- the version each package has after this run
  for _, cfg in ipairs(order) do
    local name, have = cfg.name, installed[cfg.name]
    if cfg.kept or (have and keepNewer and (compare(have.version, cfg.version) or -1) >= 0) then
      io.write(name .. " " .. have.version .. " (installed, kept)\n")
      final[name] = have.version
    else
      io.write(name .. " " .. tostring(cfg.version) .. "\n")
      -- a package once installed on purpose stays so
      local auto = not named[name] or autoOf(name)
      if have and not have.auto then auto = false end
      if copy(cfg, source, "/", auto) then
        final[name] = cfg.version
      else
        failed = failed + 1
      end
    end
    for dep, want in pairs(cfg.depends or {}) do
      if final[dep] and not satisfies(final[dep], want) then
        io.stderr:write("  warning: " .. name .. " wants " .. dep .. " " .. want
                        .. ", " .. dep .. " is " .. final[dep] .. "\n")
      end
    end
  end
  return failed
end

---------------------------------------------------------------- uninstall

local OWN_FOLDERS = {"/usr/lib/pk/", "/usr/share/pk/", "/etc/pk/"}

-- Removes the folders of path that became empty, but only inside our own
-- folders, never the shared ones like /usr/bin.
local function removeEmptyParents(path)
  local dir = fs.path(path)
  while true do
    local inside = false
    for _, own in ipairs(OWN_FOLDERS) do
      if dir:sub(1, #own) == own and #dir > #own then inside = true end
    end
    if not inside or not fs.isDirectory(dir) or fs.list(dir)() then return end
    fs.remove(dir)
    dir = fs.path((dir:gsub("/$", "")))
  end
end

-- Names in records (not in gone) that depend on name.
local function dependents(name, records, gone)
  local list = {}
  for other, record in pairs(records) do
    if not gone[other] and (record.depends or {})[name] then list[#list + 1] = other end
  end
  table.sort(list)
  return list
end

-- Auto packages that nothing left needs once gone is removed, repeated
-- until nothing changes.
local function unneeded(records, gone)
  local found = {}
  local changed = true
  while changed do
    changed = false
    for name, record in pairs(records) do
      if not gone[name] and not found[name] and record.auto then
        local all = {}
        for k in pairs(gone) do all[k] = true end
        for k in pairs(found) do all[k] = true end
        all[name] = true
        if #dependents(name, records, all) == 0 then
          found[name] = true
          changed = true
        end
      end
    end
  end
  return sortedKeys(found)
end

local function askYes(question)
  io.write(question .. " [Y/n] ")
  return ((io.read() or "n") .. "y"):match("^%s*[Yy]") ~= nil
end

-- A checkbox menu in the terminal. items: {label, on}. Changes on and
-- returns true on Enter, false on Q.
local function menu(items)
  local blink = term.getCursorBlink()
  term.setCursorBlink(false)
  for _ = 1, #items + 1 do io.write("\n") end
  local _, bottom = term.getCursor()
  local top = bottom - #items - 1
  local at = 1
  local result
  while result == nil do
    for i, item in ipairs(items) do
      term.setCursor(1, top + i - 1)
      term.clearLine()
      term.write((i == at and "> " or "  ") .. (item.on and "[x] " or "[ ] ") .. item.label, false)
    end
    term.setCursor(1, top + #items)
    term.clearLine()
    term.write("Up/Down move  Space toggle  Enter confirm  Q cancel", false)
    local _, _, _, code = event.pull("key_down")
    if code == keys.up then
      at = at > 1 and at - 1 or #items
    elseif code == keys.down then
      at = at < #items and at + 1 or 1
    elseif code == keys.space then
      items[at].on = not items[at].on
    elseif code == keys.enter or code == keys.numpadenter then
      result = true
    elseif code == keys.q then
      result = false
    end
  end
  term.setCursor(1, bottom)
  term.setCursorBlink(blink)
  return result
end

local function uninstall(names, options)
  local records = loadRecords("/")
  local gone = {}
  for _, name in ipairs(names) do
    if not records[name] then
      io.stderr:write(name .. ": not installed\n")
      return 1
    end
    gone[name] = true
  end
  for _, name in ipairs(names) do
    local users = dependents(name, records, gone)
    if #users > 0 then
      local text = name .. " is needed by " .. table.concat(users, ", ")
      if not options.force then
        io.stderr:write(text .. ". Use --force to remove it anyway.\n")
        return 1
      end
      io.stderr:write("warning: " .. text .. "\n")
    end
  end

  local extra = options.deps and unneeded(records, gone) or {}
  local list = table.concat(names, ", ")
  if #extra == 0 then
    if options.deps then io.write("No dependencies that are no longer needed.\n") end
    if not options.yes and not askYes("Remove " .. list .. "?") then
      io.write("Cancelled.\n")
      return 0
    end
  elseif not options.yes then
    io.write("Removing " .. list .. ". Also remove these packages? Nothing else needs them:\n")
    local items = {}
    for _, name in ipairs(extra) do
      items[#items + 1] = {name = name, label = name .. " " .. records[name].version, on = true}
    end
    if not menu(items) then
      io.write("Cancelled.\n")
      return 0
    end
    -- unchecked ones stay and count as installed on purpose from now on;
    -- so do checked ones a kept package still needs
    local keep = {}
    for _, item in ipairs(items) do
      if item.on then gone[item.name] = true
      else
        keep[item.name] = true
        records[item.name].auto = nil
        saveRecord("/", records[item.name])
      end
    end
    local changed = true
    while changed do
      changed = false
      for _, name in ipairs(extra) do
        if gone[name] and #dependents(name, records, gone) > 0 then
          gone[name] = nil
          changed = true
        end
      end
    end
  else
    for _, name in ipairs(extra) do gone[name] = true end
  end

  -- files still listed by a package that stays are not deleted
  local owned = {}
  for name, record in pairs(records) do
    if not gone[name] then
      for _, target in ipairs(record.files or {}) do owned[target] = true end
    end
  end
  for _, name in ipairs(sortedKeys(gone)) do
    io.write("removing " .. name .. " " .. records[name].version .. "\n")
    for _, target in ipairs(records[name].files or {}) do
      if not owned[target] then
        fs.remove(target)
        removeEmptyParents(target)
      end
    end
    local path = fs.concat(RECORDS, name .. ".cfg")
    fs.remove(path)
    removeEmptyParents(path)
  end
  io.write("Done.\n")
  return 0
end

---------------------------------------------------------------- pack

local INSTALLER = [[
-- Run by OpenOS `install` instead of copying this disk: lets pk install
-- the packages on it, with version checks. Written by pk pack.
local pk = assert(loadfile(install.from .. ".pk/pk.lua"))
pk("install", "--from=" .. install.from)
]]

local function pack(target, specs, source)
  local root = shell.resolve(target)
  if not fs.isDirectory(root) then
    io.stderr:write(target .. ": not a folder\n")
    return 1
  end
  io.write("from " .. source.label .. " to " .. root .. "\n")
  local order, seen = {}, {}
  local named = {}
  for _, spec in ipairs(specs) do named[spec.name] = true end
  for _, spec in ipairs(specs) do
    if not collect(spec.name, source, order, seen, {}, nil, spec.version, spec.version ~= nil) then
      return 1
    end
  end
  for _, cfg in ipairs(order) do
    io.write(cfg.name .. " " .. tostring(cfg.version) .. (named[cfg.name] and "" or " (dependency)") .. "\n")
    if not copy(cfg, source, root, not named[cfg.name]) then return 1 end
  end
  if options.installer then
    local self = os.getenv("_")
    if not (self and self:match("pk%.lua$")) then self = "/usr/bin/pk.lua" end
    local code = readFile(self)
    if not code or not writeFile(fs.concat(root, ".pk/pk.lua"), code)
       or not writeFile(fs.concat(root, ".install"), INSTALLER) then
      io.stderr:write("writing the installer failed\n")
      return 1
    end
    io.write("installer: pk\n")
  end
  io.write("Done. On the other computer, insert the disk and type install.\n")
  return 0
end

---------------------------------------------------------------- commands

local USAGE = [[
Usage:
  pk install [--ref=<branch or tag>] [--from=<folder>] [<package>[@<version>]...]
  pk uninstall [--deps] [--force] [--yes] <package>...
  pk pack [--installer] [--github] [--ref=...] [--from=...] <target> <package>[@<version>]...
  pk list
]]

local args, options = shell.parse(...)
local command = table.remove(args, 1)
local target = command == "pack" and table.remove(args, 1)
local specs, reason = parseSpecs(args)
local source
if specs and (command == "install" or command == "pack") then
  source, reason = sourceOf(options, command == "pack" and "here" or "tags", specs)
end
if not specs or reason then
  io.stderr:write(tostring(reason) .. "\n")
  return
end

if command == "install" then
  local wanted, keepNewer, autoOf = specs, false, function() return false end
  if #specs == 0 then
    if not source.names or not options.from then
      io.write(USAGE)
      return
    end
    -- everything on a packed disk, as it was packed
    local disk = loadRecords(shell.resolve(options.from))
    wanted, keepNewer = {}, true
    for _, name in ipairs(source.names()) do wanted[#wanted + 1] = {name = name} end
    autoOf = function(name) return disk[name].auto == true end
  end
  io.write("from " .. source.label .. "\n")
  local failed = install(source, wanted, keepNewer, autoOf)
  if failed > 0 then
    io.stderr:write(failed .. " failed.\n")
  else
    io.write("Done. Type reboot before using a new or changed library.\n")
  end

elseif command == "uninstall" and #args > 0 then
  uninstall(args, options)

elseif command == "pack" and target and #specs > 0 then
  pack(target, specs, source)

elseif command == "list" then
  local records = loadRecords("/")
  local names = sortedKeys(records)
  if #names == 0 then io.write("nothing installed\n") end
  for _, name in ipairs(names) do
    io.write(name .. " " .. tostring(records[name].version)
             .. (records[name].auto and " (auto)" or "") .. "\n")
  end

else
  io.write(USAGE)
end
