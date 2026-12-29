-- pk: the package manager of PKsystems (#11).
--
--   pk install [--ref=<branch or tag>] [--from=<folder>] [<package>[@<version>]...]
--   pk update [--stable] [--yes] [<package>...]
--   pk uninstall [--deps] [--force] [--yes] <package>...
--   pk search [--ref=...] [--from=...] [<text>]
--   pk pack [--installer] [--label=...] [--clean] [--yes] [--github] [--ref=...] [--from=...] <target> <package>[@<version>]...
--   pk list
--   pk check [--on|--off|--quiet]
--
-- update     installs the version on main (D27) of each installed package,
--            or of those named, if it is newer and compatible (D16);
--            newer dependencies come along; pk itself last. Newer
--            incompatible versions are only shown.
-- search     lists the packages (on main), or those whose name or
--            description holds <text>; with --ref those on a branch,
--            with --from those in a folder or on a disk.
-- check      says which packages can be updated. --quiet asks GitHub
--            only once per boot and says nothing if there is nothing;
--            --on / --off put it into /home/.shrc, run at shell start.
-- install    reads the package's package.cfg (D15, D18), installs missing
--            dependencies first, then copies its files. Packages named on
--            the command line are installed again even if present;
--            dependencies that are already installed are kept. A kept
--            dependency that is older than asked for is replaced; one
--            that is newer than fits stays, with a warning.
--            Without packages and with --from=<packed disk> it offers
--            the packages named when packing in a checkbox menu (not
--            those installed in the same or a newer version); --yes
--            takes them without asking.
-- services   a file /etc/rc.d/<name>.lua is an OpenOS rc service. pk
--            never turns one on, it says how; before removing its file
--            (uninstall, or an update that drops it) pk stops it and
--            turns it off; after updating one that is on it asks for a
--            reboot.
-- setup      a package may name a setup command in package.cfg:
--              setup = { command = "dns server", text = "find ... and trust it" }
--            After installing it for the first time, pk offers it
--            ("Set up dns: <text>? [Y/n]") and runs it as if typed; not
--            with --yes, and not when a library that is in use was
--            replaced (then after a reboot). pk runs no other code.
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
--            A disk with an earlier pack is added to (after asking); a
--            disk with other files is refused; --clean erases it first.
-- list       shows the installed packages and their versions, and newer
--            ones known from the last time GitHub was asked.
--
-- Sources for install and pack:
--   GitHub main default for install, update, check, search (--github
--               for pack): main counts as stable (D27)
--   name@version  that tagged version <package>-v<version> (D2), its
--               dependencies from their newest fitting tags (D16)
--   --ref       everything from one branch or tag on GitHub
--   --from      either a folder with one folder per package, like
--               packages/ in the repository, or a packed disk (it has
--               etc/pk/installed/)
--
-- What is installed is kept per package in /etc/pk/installed/<name>.cfg:
-- version, description, depends, the files it wrote, auto = true if
-- it came only as a dependency, and ref, the work branch, for a version
-- recorded as <version>-dev (D25). One file per package, so that copying a
-- packed disk adds entries without overwriting others.

local event = require("event")
local fs = require("filesystem")
local keys = require("keyboard").keys
local serialization = require("serialization")
local shell = require("shell")
local term = require("term")

local REPO = "https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/"
local API = "https://api.github.com/repos/PhilippKochendoerfer/PKsystems/git/matching-refs/tags/"
local CONTENTS = "https://api.github.com/repos/PhilippKochendoerfer/PKsystems/contents/packages?ref="
local RECORDS = "/etc/pk/installed/"
local LATEST = "/etc/pk/latest.cfg"         -- the last tag index, for list and check
local CHECKED = "/tmp/pk-checked"           -- pk check asked GitHub since boot
local SHRC = "/home/.shrc"                  -- run by OpenOS /etc/profile.lua
local CHECK_LINE = "pk check --quiet"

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

-- "0.1.0" or, on work branches, "0.1.0-dev" as recorded from them (D25): {0, 1, 0, pre =
-- {"dev", 3}}; nil if it is not a version.
local function parse(v)
  local a, b, c, rest = tostring(v):match("^(%d+)%.(%d+)%.(%d+)(.*)$")
  if not a then return nil end
  local version = {tonumber(a), tonumber(b), tonumber(c)}
  if rest ~= "" then
    local pre = rest:match("^%-([%w%.]+)$")
    if not pre then return nil end
    version.pre = {}
    for part in pre:gmatch("[^%.]+") do
      version.pre[#version.pre + 1] = tonumber(part) or part
    end
  end
  return version
end

-- -1, 0 or 1; nil if one is not a version. As in semver, a version with
-- a suffix comes before the one without: 0.1.0-dev.9 < 0.1.0, and
-- dev.2 < dev.10.
local function compare(a, b)
  local x, y = parse(a), parse(b)
  if not x or not y then return nil end
  for i = 1, 3 do
    if x[i] ~= y[i] then return x[i] < y[i] and -1 or 1 end
  end
  if not x.pre or not y.pre then
    if x.pre == y.pre then return 0 end
    return x.pre and -1 or 1
  end
  for i = 1, math.max(#x.pre, #y.pre) do
    local p, q = x.pre[i], y.pre[i]
    if p == nil or q == nil then return p == nil and -1 or 1 end
    if p ~= q then
      if type(p) == type(q) then return p < q and -1 or 1 end
      return type(p) == "number" and -1 or 1     -- numbers before words
    end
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

-- A development version of a work branch, like 0.1.0-dev (D25)?
local function isDev(v)
  local version = parse(v)
  return version ~= nil and version.pre ~= nil
end

-- The version a package from source is recorded as: from a work branch
-- (--ref other than main or a tag) its planned version gets "-dev"
-- (D25), so that the release on main counts as newer.
local function recordedVersion(cfg, source)
  if source.devRef and not isDev(cfg.version) then
    return tostring(cfg.version) .. "-dev"
  end
  return cfg.version
end

local function warnDev(name, version)
  io.stderr:write("warning: " .. name .. " " .. version .. " is a development version, not tested\n")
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

-- A GitHub API answer: the body if it is a JSON list, else nil and the
-- reason (e.g. the rate limit).
local function apiList(url)
  local body, reason = download(url)
  if not body then return nil, reason end
  if not body:match("^%s*%[") then
    return nil, body:match('"message"%s*:%s*"([^"]*)"') or "unexpected answer"
  end
  return body
end

-- The repository layout: <package>/package.cfg and the files beside it.
-- names() lists the packages, or nil and the reason.
local function repoSource(get, label, names)
  return {
    label = label,
    package = function(name) return parseCfg(name, get(name, "package.cfg")) end,
    read = get,
    names = names,
  }
end

---------------------------------------------------------------- tags
-- All tags <package>-v<version> on GitHub, asked once per run with one
-- API request: name -> versions, newest first. Each successful answer is
-- kept in LATEST for pk list and pk check.

local tagCache
local function tagIndex()
  if tagCache then return tagCache end
  local body, reason = apiList(API)
  if not body then return nil, reason end
  local index = {}
  for name, version in body:gmatch('"refs/tags/([^"]-)%-v(%d+%.%d+%.%d+)"') do
    index[name] = index[name] or {}
    table.insert(index[name], version)
  end
  for _, list in pairs(index) do
    table.sort(list, function(a, b) return compare(a, b) > 0 end)
  end
  tagCache = index
  writeFile(LATEST, serialization.serialize(index))
  return index
end

-- Per installed package that has a newer tag: {name, have, best =
-- newest compatible version or nil, newest}. index: from tagIndex or
-- LATEST; only: a set of names, or nil for all.
local function updatesOf(index, records, only)
  local list = {}
  for _, name in ipairs(sortedKeys(records)) do
    local have, versions = records[name].version, index[name]
    if versions and (not only or only[name]) and (compare(versions[1], have) or 0) > 0 then
      local best
      for _, version in ipairs(versions) do
        if (compare(version, have) or 0) > 0 and satisfies(version, have) then
          best = version
          break
        end
      end
      list[#list + 1] = {name = name, have = have, best = best, newest = versions[1]}
    end
  end
  return list
end

-- "2 packages can be updated (ui, counter): pk update", or nil.
local function updateNotice(updates)
  local names = {}
  for _, u in ipairs(updates) do
    if u.best then names[#names + 1] = u.name end
  end
  if #names == 0 then return nil end
  return #names .. (#names == 1 and " package" or " packages") .. " can be updated ("
         .. table.concat(names, ", ") .. "): pk update"
end

---------------------------------------------------------------- main
-- D27: by default packages come from main, which counts as stable (D25:
-- only finished versions). The version on main of each package named,
-- read from its package.cfg (no API request): name -> {version}, or
-- false when it is not on main. Kept in LATEST for pk list and check.

local MAIN = "main"
local mainCache
local function mainIndex(names)
  mainCache = mainCache or {}
  local asked, failed, reason = 0, 0, nil
  for _, name in ipairs(names) do
    if mainCache[name] == nil then
      asked = asked + 1
      local text, why = download(REPO .. MAIN .. "/packages/" .. name .. "/package.cfg")
      if not text then failed, reason = failed + 1, why end
      local cfg = parseCfg(name, text)
      mainCache[name] = cfg and parse(cfg.version) and {cfg.version} or false
    end
  end
  if asked > 0 and failed == asked then
    mainCache = nil
    return nil, reason
  end
  writeFile(LATEST, serialization.serialize(mainCache))
  return mainCache
end

-- GitHub, each package from one of its tags <package>-v<version>: the
-- version asked for exactly, else the newest that fits the version
-- asked for (D16), else the newest. A dependency without a fitting tag
-- is taken from where the package that needs it came from.
local function tagSource()
  local refOf = {}

  local function get(name, path)
    return download(REPO .. refOf[name] .. "/packages/" .. name .. "/" .. path)
  end

  return {
    label = "GitHub, tested versions (tags)",
    from = function(name) return refOf[name] and ("GitHub tag " .. refOf[name]) end,
    read = get,
    names = function()
      local index, reason = tagIndex()
      if not index then return nil, reason end
      return sortedKeys(index)
    end,
    package = function(name, want, exact, parent)
      local ref
      if exact then
        ref = name .. "-v" .. want
        local index = tagIndex()
        if index then
          local found = false
          for _, version in ipairs(index[name] or {}) do
            if version == want then found = true end
          end
          if not found then return nil, "no tag " .. ref end
        end
      else
        local index, reason = tagIndex()
        if not index then return nil, "no list of tags: " .. tostring(reason) end
        for _, version in ipairs(index[name] or {}) do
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
    packed = true,
  }
end

-- default: "github" (main, D27) or "here" (this computer). specs ask for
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
    end, root, function()
      local list = {}
      for entry in fs.list(root) do
        local name = entry:gsub("/$", "")
        if fs.exists(fs.concat(root, name, "package.cfg")) then list[#list + 1] = name end
      end
      table.sort(list)
      return list
    end)
  end
  if options.ref or not versioned and (default ~= "here" or options.github) then
    -- D27: without anything else, main
    local ref = options.ref or MAIN
    local source = repoSource(function(name, path)
      return download(REPO .. ref .. "/packages/" .. name .. "/" .. path)
    end, "GitHub " .. ref, function()
      local body, reason = apiList(CONTENTS .. ref)
      if not body then return nil, reason end
      local list = {}
      for name in body:gmatch('"path"%s*:%s*"packages/([^"/]+)"') do list[#list + 1] = name end
      table.sort(list)
      return list
    end)
    -- a work branch: neither main nor a tag <package>-v<version> (D25)
    if ref ~= MAIN and not ref:match("%-v%d+%.%d+%.%d+$") then
      source.devRef = ref
    end
    return source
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
local function collect(name, source, order, seen, path, kept, want, exact, parent, quiet)
  local function say(text) if not quiet then io.stderr:write(text .. "\n") end end
  if seen[name] then return true end
  if path[name] then
    say(name .. ": dependency loop")
    return false, "dependency loop"
  end
  local have = kept and kept(name, want)
  if have then
    seen[name] = {name = name, version = have.version, depends = {}, kept = true}
    order[#order + 1] = seen[name]
    return true
  end
  path[name] = true
  local cfg, reason = source.package(name, want, exact, parent)
  if not cfg then
    say(name .. ": no package (" .. tostring(reason) .. ")")
    return false, reason
  end
  for _, dep in ipairs(sortedKeys(cfg.depends or {})) do
    local ok, why = collect(dep, source, order, seen, path, kept, cfg.depends[dep], false, name, quiet)
    if not ok then
      say(name .. ": dependency " .. dep .. " failed")
      return false, why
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
  return saveRecord(root, {name = cfg.name, version = recordedVersion(cfg, source),
                           ref = source.devRef,
                           description = cfg.description, depends = cfg.depends or {},
                           files = written, auto = auto or nil})
end

---------------------------------------------------------------- services

-- OpenOS rc services: a package file /etc/rc.d/<name>.lua is one. pk
-- never turns a service on (a package may serve clients and servers
-- alike); it says how, and turns one off before removing its file, so
-- that OpenOS does not report a missing service at every boot.
-- (rc: read in OpenOS 1.8.9, bin/rc.lua and lib/rc.lua.)

local function serviceOf(target)
  return target:match("^/etc/rc%.d/([^/]+)%.lua$")
end

local function serviceEnabled(name)
  local env = {}
  local chunk = loadfile("/etc/rc.cfg", "t", env)
  if chunk and pcall(chunk) then
    for _, enabled in ipairs(env.enabled or {}) do
      if enabled == name then return true end
    end
  end
  return false
end

-- Before its file goes: stop the service if rc has it loaded, and take
-- it out of /etc/rc.cfg.
local function stopService(name)
  local rc = require("rc")
  local loaded = rc.loaded[name]
  if loaded and type(loaded.stop) == "function" then
    io.write("  stopping service " .. name .. "\n")
    pcall(loaded.stop)
  end
  rc.unload(name)
  if serviceEnabled(name) then
    io.write("  turning off service " .. name .. " (rc " .. name .. " disable)\n")
    shell.execute("rc " .. name .. " disable")
  end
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
  -- Installed dependencies are kept and not asked for again, unless
  -- they are older than asked for: then they are replaced. One that is
  -- newer than fits stays (with a warning below), as going back could
  -- break the packages that wanted it newer.
  local function kept(name, want)
    local have = installed[name]
    if named[name] or not have then return nil end
    if want and not satisfies(have.version, want) and (compare(have.version, want) or 1) < 0 then
      return nil
    end
    return have
  end
  local order, seen, failed = {}, {}, 0
  for _, spec in ipairs(wanted) do
    if not collect(spec.name, source, order, seen, {}, kept, spec.version, spec.version ~= nil) then
      failed = failed + 1
    end
  end
  -- pk itself last: it has no dependencies, and if it fails, the rest
  -- is done
  for i, cfg in ipairs(order) do
    if cfg.name == "pk" then
      table.remove(order, i)
      order[#order + 1] = cfg
      break
    end
  end

  local final = {}   -- the version each package has after this run
  local devs = {}    -- development versions installed in this run
  -- setup commands of packages new on this computer; those named first,
  -- e.g. a dns server set up first needs no trust in another one
  local setups = {named = {}, deps = {}}
  local stale = false -- a library in use was replaced: reboot first
  for _, cfg in ipairs(order) do
    local name, have = cfg.name, installed[cfg.name]
    if cfg.kept or (have and keepNewer and (compare(have.version, cfg.version) or -1) >= 0) then
      io.write(name .. " " .. have.version .. " (installed, kept)\n")
      final[name] = have.version
    else
      local shown = recordedVersion(cfg, source)
      if have and have.version == shown then
        io.write(name .. " " .. have.version .. " (again)\n")
      else
        io.write(name .. " " .. (have and (have.version .. " -> ") or "") .. tostring(shown) .. "\n")
      end
      -- a package once installed on purpose stays so
      local auto = not named[name] or autoOf(name)
      if have and not have.auto then auto = false end
      if copy(cfg, source, "/", auto) then
        final[name] = cfg.version
        if isDev(shown) then devs[#devs + 1] = {name = name, version = shown} end
        -- files the old version had and the new one has not
        local had = {}
        if have then
          local now = {}
          for _, target in pairs(cfg.files or {}) do now[target] = true end
          for _, target in ipairs(have.files or {}) do
            had[target] = true
            if not now[target] then
              if serviceOf(target) then stopService(serviceOf(target)) end
              fs.remove(target)
            end
          end
        end
        -- services: how to turn on a new one; a reboot for a changed one
        -- that is on, as rc and require keep the old code until then
        for _, target in pairs(cfg.files or {}) do
          local service = serviceOf(target)
          if service and not had[target] and not serviceEnabled(service) then
            io.write("  service " .. service .. " installed, off. To run it here: rc "
                     .. service .. " enable; rc " .. service .. " start\n")
          elseif service and had[target] and serviceEnabled(service) then
            io.write("  service " .. service .. " is on: reboot to run the new version\n")
          end
        end
        if name == "pk" and not have then
          io.write("Tip: pk check --on shows available updates when the shell starts.\n")
        end
        if not have and type(cfg.setup) == "table" and type(cfg.setup.command) == "string" then
          local list = named[name] and setups.named or setups.deps
          list[#list + 1] = {name = name, command = cfg.setup.command, text = cfg.setup.text}
        end
        -- a replaced library that a program already loaded stays old
        -- until reboot (require keeps it; read in OpenOS 1.8.9,
        -- lib/package.lua)
        if have then
          for _, target in pairs(cfg.files or {}) do
            local module = target:match("^/usr/lib/(.+)%.lua$")
            if module and package.loaded[(module:gsub("/", "."))] then stale = true end
          end
        end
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
  for _, cfg in ipairs(devs) do warnDev(cfg.name, cfg.version) end
  local all = setups.named
  for _, s in ipairs(setups.deps) do all[#all + 1] = s end
  return failed, all, stale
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

-- Offers the setup commands of newly installed packages.
local function offerSetups(setups, stale, options)
  for _, s in ipairs(setups) do
    local what = s.text and (": " .. s.text) or ""
    if stale or options.yes then
      io.write("To set up " .. s.name .. what .. (stale and ", after reboot" or "") .. ": " .. s.command .. "\n")
    elseif askYes("Set up " .. s.name .. what .. "? (runs: " .. s.command .. ")") then
      shell.execute(s.command)
    else
      io.write("Later: " .. s.command .. "\n")
    end
  end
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
        if serviceOf(target) then stopService(serviceOf(target)) end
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
pk("install", "--from=" .. install.from, "--installer-run")
]]

-- Files and folders below root, as paths starting with "/"; folders
-- deepest first.
local function scan(root, rel, files, dirs)
  for entry in fs.list(fs.concat(root, rel)) do
    local path = rel .. "/" .. (entry:gsub("/$", ""))
    if entry:sub(-1) == "/" then
      scan(root, path, files, dirs)
      dirs[#dirs + 1] = path
    else
      files[#files + 1] = path
    end
  end
  return files, dirs
end

local function bare(p) return (p:gsub("^/+", ""):gsub("/+$", "")) end

local function askNo(question)
  io.write(question .. " [y/N] ")
  return (io.read() or ""):match("^%s*[Yy]") ~= nil
end

local function pack(target, specs, source, options)
  local root = shell.resolve(target)
  if not fs.isDirectory(root) then
    io.stderr:write(target .. ": not a folder\n")
    return 1
  end
  local proxy, mount = fs.get(root)
  local wholeDisk = proxy and mount and bare(mount) == bare(root) and bare(root) ~= ""

  -- What is on the disk already: an earlier pack (records, their files,
  -- the installer) or other files.
  local files, dirs = scan(root, "", {}, {})
  local disk = loadRecords(root)
  if options.clean then
    if not wholeDisk then
      io.stderr:write("--clean only erases whole disks, not a folder like " .. root .. "\n")
      return 1
    end
    if #files > 0 then
      if not askNo("Erase all " .. #files .. " files on " .. root .. "?") then
        io.write("Cancelled.\n")
        return 0
      end
      for _, f in ipairs(files) do fs.remove(fs.concat(root, f)) end
      for _, d in ipairs(dirs) do fs.remove(fs.concat(root, d)) end
      files, disk = {}, {}
    end
  elseif #files > 0 then
    local known = {["/.install"] = true, ["/.pk/pk.lua"] = true, ["/.pk/version"] = true}
    for name, record in pairs(disk) do
      known[RECORDS .. name .. ".cfg"] = true
      for _, f in ipairs(record.files or {}) do known[f] = true end
    end
    local other = {}
    for _, f in ipairs(files) do
      if not known[f] then other[#other + 1] = f end
    end
    if #other > 0 then
      io.stderr:write(root .. " holds other files, e.g. " .. other[1]
        .. (#other > 1 and (" and " .. (#other - 1) .. " more") or "")
        .. ". OpenOS install would copy them too. Use --clean to erase the disk first.\n")
      return 1
    end
    local list = {}
    for _, name in ipairs(sortedKeys(disk)) do
      list[#list + 1] = name .. " " .. tostring(disk[name].version)
    end
    if not options.yes and not askYes(root .. " holds " .. table.concat(list, ", ") .. ". Add to it?") then
      io.write("Cancelled.\n")
      return 0
    end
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
    local old = disk[cfg.name]
    io.write(cfg.name .. " " .. (old and (old.version .. " -> ") or "") .. tostring(cfg.version)
             .. (named[cfg.name] and "" or " (dependency)") .. "\n")
    -- named once, stays named on this disk
    local auto = not named[cfg.name] and not (old and not old.auto)
    if not copy(cfg, source, root, auto) then return 1 end
    if isDev(cfg.version) then warnDev(cfg.name, cfg.version) end
    if old then
      local now = {}
      for _, t in pairs(cfg.files or {}) do now[t] = true end
      for _, t in ipairs(old.files or {}) do
        if not now[t] then fs.remove(fs.concat(root, t)) end
      end
    end
  end
  disk = loadRecords(root)

  -- the label, from all packages named on the disk, those of this
  -- pack first; only on a whole disk, not a folder
  if wholeDisk and proxy.setLabel then
    -- Tries the labels from the most telling to the shortest and keeps
    -- the first that the disk takes whole (read back), so pk needs not
    -- know how long a label may be.
    local tries
    if type(options.label) == "string" then
      tries = {options.label}
    else
      local shown, has = {}, {}
      local function add(name)
        if not has[name] and disk[name] and not disk[name].auto and not disk[name].offered then
          has[name] = true
          shown[#shown + 1] = name
        end
      end
      for _, spec in ipairs(specs) do add(spec.name) end
      for _, name in ipairs(sortedKeys(disk)) do add(name) end
      if #shown > 1 then
        for i, name in ipairs(shown) do
          if name == "pk" then table.remove(shown, i) break end
        end
      end
      local first = shown[1]
      if #shown == 1 then
        local v = tostring(disk[first].version)
        tries = {"PKsystems " .. first .. " " .. v, "PKsystems " .. first,
                 "PK " .. first .. " " .. v, "PK " .. first}
      else
        local more = " +" .. (#shown - 1)
        tries = {"PKsystems " .. first .. more, "PK " .. first .. more, "PK " .. first}
      end
    end
    local label
    for _, try in ipairs(tries) do
      local ok = pcall(proxy.setLabel, try)
      local got = ok and proxy.getLabel and proxy.getLabel()
      if got == try then
        label = try
        break
      end
      label = got or label   -- what the disk made of it, if no try fits
    end
    if label then io.write("label: " .. label .. "\n") end
  end

  -- the installer: if asked for, and renewed if the disk has one, so
  -- that no old pk stays on it
  if options.installer or fs.exists(fs.concat(root, ".install")) then
    -- pk also goes onto the disk as a package, offered (not picked to
    -- begin with) unless it was named: from outside one cannot see that
    -- the disk holds it. It is renewed with every pack.
    if not disk.pk or disk.pk.offered then
      local order, seen = {}, {}
      local ok, why = collect("pk", source, order, seen, {}, nil, nil, false, nil, true)
      if ok then
        for _, cfg in ipairs(order) do
          if cfg.name == "pk" and copy(cfg, source, root, false) then
            local record = loadRecords(root).pk
            record.offered = true
            saveRecord(root, record)
            io.write("pk " .. tostring(cfg.version) .. " (offered, from "
                     .. (source.from and source.from("pk") or source.label) .. ")\n")
          end
        end
      else
        io.write("pk not offered: not found in " .. source.label .. " (" .. tostring(why) .. ")\n")
      end
      disk = loadRecords(root)
    end
    -- The installer is the pk on the disk, if any; else the one running.
    -- Its version goes along, so that a newer installed pk can take over.
    local self, version, origin
    if disk.pk then
      self, version, origin = fs.concat(root, "/usr/bin/pk.lua"), disk.pk.version, "the pk on the disk"
    else
      self = os.getenv("_")
      if not (self and self:match("pk%.lua$")) then self = "/usr/bin/pk.lua" end
      version, origin = (loadRecords("/").pk or {}).version, "the pk running here"
    end
    local code = readFile(self)
    if not code or not writeFile(fs.concat(root, ".pk/pk.lua"), code)
       or not writeFile(fs.concat(root, ".pk/version"), tostring(version or "0.0.0"))
       or not writeFile(fs.concat(root, ".install"), INSTALLER) then
      io.stderr:write("writing the installer failed\n")
      return 1
    end
    io.write("installer: pk " .. tostring(version or "(version unknown)") .. " (" .. origin .. ")\n")
  end
  io.write("Done. On the other computer, insert the disk and type install.\n")
  return 0
end

---------------------------------------------------------------- commands

---------------------------------------------------------------- update

local function update(names, options)
  local records = loadRecords("/")
  local only
  if #names > 0 then
    only = {}
    for _, name in ipairs(names) do
      if not records[name] then
        io.stderr:write(name .. ": not installed\n")
        return 1
      end
      only[name] = true
    end
  end
  local index, reason = mainIndex(sortedKeys(only or records))
  if not index then
    io.stderr:write("cannot read main on GitHub: " .. tostring(reason) .. "\n")
    return 1
  end
  local specs = {}
  if options.stable then
    -- every dev version back to the version on main (D27)
    for _, name in ipairs(sortedKeys(records)) do
      local have = records[name].version
      if (not only or only[name]) and isDev(have) then
        if index[name] then
          local best = index[name][1]
          io.write(name .. " " .. have .. " -> " .. best
                   .. ((compare(best, have) or 0) < 0 and " (back to stable)" or "") .. "\n")
          specs[#specs + 1] = {name = name}
        else
          io.stderr:write("warning: " .. name .. " " .. have .. ": not on main, kept\n")
        end
      end
    end
    if #specs == 0 then
      io.write("No development versions to replace.\n")
      return 0
    end
  end
  for _, u in ipairs(options.stable and {} or updatesOf(index, records, only)) do
    if u.best then
      io.write(u.name .. " " .. u.have .. " -> " .. u.best .. "\n")
      specs[#specs + 1] = {name = u.name}
    else
      io.write("(" .. u.name .. " " .. u.newest .. " on main is not compatible with "
               .. u.have .. ": pk install " .. u.name .. ")\n")
    end
  end
  if #specs == 0 then
    io.write("Everything is up to date.\n")
    return 0
  end
  if not options.yes and not askYes("Update?") then
    io.write("Cancelled.\n")
    return 0
  end
  local failed = install(sourceOf({}, "github", specs), specs, false, function(name)
    return records[name].auto == true
  end)
  if failed > 0 then
    io.stderr:write(failed .. " failed.\n")
    return 1
  end
  io.write("Done. Type reboot before using a new or changed library.\n")
  return 0
end

---------------------------------------------------------------- search

local function search(text, source)
  local names, reason = source.names and source.names()
  if not names then
    io.stderr:write("cannot list packages: " .. tostring(reason or "not here") .. "\n")
    return 1
  end
  local records = loadRecords("/")
  local needle = text and text:lower()
  local found = 0
  for _, name in ipairs(names) do
    local cfg = source.package(name)
    local description = cfg and cfg.description or ""
    if not needle or name:lower():find(needle, 1, true)
       or description:lower():find(needle, 1, true) then
      found = found + 1
      local have = records[name] and (" (" .. records[name].version .. ")") or ""
      io.write(name .. " " .. tostring(cfg and cfg.version or "?") .. have
               .. "  " .. description .. "\n")
    end
  end
  if found == 0 then io.write("nothing found\n") end
  return 0
end

---------------------------------------------------------------- check

-- Turns the notice at shell start on or off: a line in /home/.shrc,
-- which OpenOS runs at shell start (read in OpenOS 1.8.9
-- /etc/profile.lua). The user's file, so only on request.
local function setCheck(on)
  local lines, present = {}, false
  for line in ((readFile(SHRC) or "") .. "\n"):gmatch("([^\n]*)\n") do
    if line == CHECK_LINE then present = true
    else lines[#lines + 1] = line end
  end
  while lines[#lines] == "" do lines[#lines] = nil end
  if on then lines[#lines + 1] = CHECK_LINE end
  if on == present then
    io.write("Already " .. (on and "on" or "off") .. ".\n")
    return 0
  end
  writeFile(SHRC, table.concat(lines, "\n") .. (#lines > 0 and "\n" or ""))
  io.write((on and "On" or "Off") .. ": " .. SHRC .. "\n")
  return 0
end

-- quiet: at shell start. Asks GitHub once per boot, otherwise uses the
-- last answer; says nothing if there is nothing to update or no answer.
local function check(quiet)
  local index, reason
  if quiet and fs.exists(CHECKED) then
    index = readTable(LATEST)
  else
    index, reason = mainIndex(sortedKeys(loadRecords("/")))
    if quiet then writeFile(CHECKED, "") end
    if not index then
      if not quiet then io.stderr:write("cannot read main on GitHub: " .. tostring(reason) .. "\n") end
      return quiet and 0 or 1
    end
  end
  local notice = index and updateNotice(updatesOf(index, loadRecords("/")))
  if notice then io.write(notice .. "\n")
  elseif not quiet then io.write("Everything is up to date.\n") end
  return 0
end

---------------------------------------------------------------- commands

local USAGE = [[
Usage:
  pk install [--ref=<branch or tag>] [--from=<folder>] [<package>[@<version>]...]
  pk update [--stable] [--yes] [<package>...]
  pk uninstall [--deps] [--force] [--yes] <package>...
  pk search [--ref=...] [--from=...] [<text>]
  pk pack [--installer] [--label=...] [--clean] [--yes] [--github] [--ref=...] [--from=...] <target> <package>[@<version>]...
  pk list
  pk check [--on|--off|--quiet]
]]

local args, options = shell.parse(...)

-- Started by a disk's .install: if this computer has a newer pk, that
-- one does the work (started without --installer-run, so it does not
-- hand over again).
if options["installer-run"] and options.from then
  local own = readFile(fs.concat(shell.resolve(options.from), ".pk/version"))
  local host = loadRecords("/").pk
  if own and host and fs.exists("/usr/bin/pk.lua") and (compare(host.version, own) or 0) > 0 then
    io.write("using the installed pk " .. host.version .. " (newer than " .. own .. " on the disk)\n")
    local installed = assert(loadfile("/usr/bin/pk.lua"))
    return installed("install", "--from=" .. options.from)
  end
end

local command = table.remove(args, 1)
local target = command == "pack" and table.remove(args, 1)
local specs, reason = parseSpecs(command == "search" and {} or args)
local source
if specs and (command == "install" or command == "pack" or command == "search") then
  source, reason = sourceOf(options, command == "pack" and "here" or "github", specs)
end
if not specs or reason then
  io.stderr:write(tostring(reason) .. "\n")
  return
end

-- After a command that asked GitHub anyway: the update notice.
local function notice()
  local index = mainCache or tagCache
  if index then
    local text = updateNotice(updatesOf(index, loadRecords("/")))
    if text then io.write(text .. "\n") end
  end
end

if command == "install" then
  local wanted, keepNewer, autoOf = specs, false, function() return false end
  if #specs == 0 then
    if not source.packed then
      io.write(USAGE)
      return
    end
    -- From a packed disk: the packages named when packing, picked in a
    -- menu if there are several; their dependencies come along as
    -- needed. Ones installed in the same or a newer version are not
    -- picked to begin with.
    local disk = loadRecords(shell.resolve(options.from))
    local installed = loadRecords("/")
    local items = {}
    for _, name in ipairs(source.names()) do
      if not disk[name].auto then
        local have = installed[name]
        local current = have and (compare(have.version, disk[name].version) or -1) >= 0
        local offered = disk[name].offered
        items[#items + 1] = {name = name, on = not current and not offered,
                             label = name .. " " .. tostring(disk[name].version)
                                     .. (have and (" (installed " .. have.version .. ")")
                                         or offered and " (optional: the package manager)" or "")}
      end
    end
    if #items > 1 and not options.yes then
      local fs_, label = fs.get(shell.resolve(options.from))
      io.write("Install from " .. tostring(fs_ and fs_.getLabel and fs_.getLabel() or label) .. ":\n")
      if not menu(items) then
        io.write("Cancelled.\n")
        return
      end
    end
    wanted, keepNewer = {}, true
    for _, item in ipairs(items) do
      if item.on or (#items == 1 and not disk[item.name].offered) then wanted[#wanted + 1] = {name = item.name} end
    end
    if #wanted == 0 then
      io.write("Nothing to install.\n")
      return
    end
    autoOf = function() return false end
  end
  io.write("from " .. source.label .. "\n")
  local failed, setups, stale = install(source, wanted, keepNewer, autoOf)
  if failed > 0 then
    io.stderr:write(failed .. " failed.\n")
  else
    io.write("Done. Type reboot before using a new or changed library.\n")
    offerSetups(setups, stale, options)
  end
  notice()

elseif command == "update" then
  update(args, options)

elseif command == "uninstall" and #args > 0 then
  uninstall(args, options)

elseif command == "search" and #args <= 1 then
  search(args[1], source)
  notice()

elseif command == "pack" and target and #specs > 0 then
  pack(target, specs, source, options)

elseif command == "list" then
  local records = loadRecords("/")
  local names = sortedKeys(records)
  local available = {}
  for _, u in ipairs(updatesOf(readTable(LATEST) or {}, records)) do
    available[u.name] = u.best or u.newest
  end
  if #names == 0 then io.write("nothing installed\n") end
  local anyDev = false
  for _, name in ipairs(names) do
    if isDev(records[name].version) then anyDev = true end
    io.write(name .. " " .. tostring(records[name].version)
             .. (records[name].auto and " (auto)" or "")
             .. (isDev(records[name].version) and (records[name].ref
                   and (" (dev, " .. records[name].ref .. ")") or " (dev)") or "")
             .. (available[name] and ("  (" .. available[name] .. " available)") or "") .. "\n")
  end
  if anyDev then
    io.write("(dev) = development version, not tested. Back to stable: pk update --stable\n")
  end

elseif command == "check" then
  if options.on or options.off then
    setCheck(options.on == true)
  else
    check(options.quiet)
  end

else
  io.write(USAGE)
end
