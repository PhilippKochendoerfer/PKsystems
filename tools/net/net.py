"""Runs the Lua tests of PKsystems packages on the PC.

    python tools/net/net.py            all tests: packages/*/tests/*.lua
    python tools/net/net.py dns        only tests of packages starting with dns

Each test file runs in Lua 5.2 and in Lua 5.3, the two Lua versions an
OpenComputers machine can have (from knowledge, not looked up), in its
own Lua state. As in tools/render, the files of all packages are found
at the places their package.cfg installs them to, read straight from
the repository; `require("pk.x")` loads /usr/lib/pk/x.lua.

A test file calls:
    test("what it checks", function() ... end)
    eq(actual, expected[, what])     ok(value[, what])
    provide("component", fake)       stand in for an OpenOS module

Needs Python 3 with lupa (Lua for Python):  pip install lupa
"""

import glob
import importlib
import os
import sys
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
LUA_VERSIONS = ("lua52", "lua53")


def installed_files(lua):
    """Every file of every package, at the place package.cfg installs it to."""
    files = {}
    unserialize = lua.eval('function(s) return load("return " .. s, "=cfg", "t", {})() end')
    for name in sorted(os.listdir(os.path.join(REPO, "packages"))):
        cfg_path = os.path.join(REPO, "packages", name, "package.cfg")
        if not os.path.exists(cfg_path):
            continue
        cfg = unserialize(open(cfg_path, encoding="utf-8").read())
        for source, target in (cfg["files"] or {}).items():
            files[target] = os.path.join(REPO, "packages", name, source)
    return files


LUA_HARNESS = r'''
local py = ...

local loaded = {}
require = function(name)
  if loaded[name] ~= nil then return loaded[name] end
  local real = py.file("/usr/lib/" .. name:gsub("%.", "/") .. ".lua")
  if not real then error("module not found: " .. name, 2) end
  local chunk = assert(loadfile(real))
  loaded[name] = chunk(name) or true
  package.loaded[name] = loaded[name] -- as OpenOS: visible to other modules
  return loaded[name]
end

-- A test can stand in for an OpenOS module: provide("component", {...})
function provide(name, value)
  loaded[name] = value
  package.loaded[name] = value
end

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

function eq(actual, expected, what)
  if actual ~= expected then
    error((what and what .. ": " or "") .. "expected " .. show(expected)
      .. ", got " .. show(actual), 2)
  end
end

function ok(value, what)
  if not value then
    error((what or "expected a true value") .. ", got " .. show(value), 2)
  end
end

local results = {}
function test(name, fn)
  local good, err = xpcall(fn, debug.traceback)
  results[#results + 1] = { name = name, good = good, err = err }
end

return function(path)
  local chunk, err = loadfile(path)
  if not chunk then
    results[#results + 1] = { name = "load", good = false, err = err }
  else
    local good, err2 = xpcall(chunk, debug.traceback)
    if not good then
      results[#results + 1] = { name = "run", good = false, err = err2 }
    end
  end
  return results
end
'''


def run_file(path, version):
    lua = importlib.import_module("lupa." + version).LuaRuntime(unpack_returned_tuples=True)
    files = installed_files(lua)
    py = lua.table_from({"file": lambda p: files.get(p)})
    run = lua.execute(LUA_HARNESS, py)
    results = run(path)
    return [(r["name"], r["good"], r["err"]) for r in results.values()]


def main():
    prefix = sys.argv[1] if len(sys.argv) > 1 else ""
    paths = sorted(p for p in glob.glob(os.path.join(REPO, "packages", "*", "tests", "*.lua"))
                   if os.path.basename(os.path.dirname(os.path.dirname(p))).startswith(prefix))
    failed = total = 0
    for path in paths:
        rel = os.path.relpath(path, REPO).replace(os.sep, "/")
        for version in LUA_VERSIONS:
            try:
                results = run_file(path, version)
            except Exception:
                results = [("harness", False, traceback.format_exc())]
            bad = [r for r in results if not r[1]]
            total += len(results)
            failed += len(bad)
            print(f"{'ok  ' if not bad else 'FAIL'} {rel} ({version}): {len(results) - len(bad)}/{len(results)}")
            for name, _, err in bad:
                print(f"     - {name}\n       " + str(err).replace("\n", "\n       "))
    print(f"\n{total - failed} of {total} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
