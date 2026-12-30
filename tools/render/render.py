"""Renders pictures of PKsystems programs for the documentation.

Runs a program from packages/ in a small imitation of OpenComputers and
OpenOS: a GPU that remembers every character and colour, the files of
all packages at the places package.cfg installs them to, and scripted
clicks. The screen is then drawn with the font of OpenComputers into a
PNG.

    python tools/render/render.py            all shots in shots.py
    python tools/render/render.py counter    only shots whose name
                                             starts with counter
    python tools/render/render.py --tier 2 reactor
                                             as on a GPU and screen of
                                             tier 2, into .cache/tier2/

A shot is drawn as on tier 3 unless it names another tier. --tier draws
the chosen shots on that tier instead, at most as large as its screen,
into tools/render/.cache/tier<N>/, so the pictures in docs/ stay as they
are.

Needs Python 3 with lupa (Lua) and Pillow:  pip install lupa pillow
The font (font.hex of OpenComputers, 4.9 MB) is downloaded once into
tools/render/.cache/.

What is imitated, and how it is known:
  - colours: as a GPU stores them, rounded by OpenComputers' weighted
    distance (read in OpenComputers master-MC1.12, util/PackedColor.scala):
    tier 3 (8 bit) 240 colours of a 6x8x5 cube and 16 greys, tier 2
    (4 bit) a palette of 16 colours, tier 1 (1 bit) black for 0 and
    white for any other colour (white: monochromeColor in the default
    configuration, application.conf)
  - screen sizes and colour depths per tier: Settings.scala, same source
  - characters: 8x16 pixels per cell, from OpenComputers' font.hex
  - not imitated: wide characters (none are used), the palette changed
    by programs, anything but the GPU calls the ui library makes
"""

import os
import sys
import urllib.request

from lupa import LuaRuntime
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
CACHE = os.path.join(HERE, ".cache")
FONT_URL = ("https://raw.githubusercontent.com/MightyPirates/OpenComputers/"
            "master-MC1.12/src/main/resources/assets/opencomputers/font.hex")

sys.path.insert(0, HERE)
from shots import SHOTS  # noqa: E402

# ------------------------------------------------------------- colours
# What each tier of GPU and screen can do (Settings.scala): colour depth
# in bits and the largest screen in characters.

TIERS = {1: (1, (50, 16)), 2: (4, (80, 25)), 3: (8, (160, 50))}

# Tier 2 (4 bit): 16 colours, which a program may change (not imitated).
PALETTE4 = [0xFFFFFF, 0xFFCC33, 0xCC66CC, 0x6699FF,
            0xFFFF33, 0x33CC33, 0xFF6699, 0x333333,
            0xCCCCCC, 0x336699, 0x9933CC, 0x333399,
            0x663300, 0x336600, 0xFF3333, 0x000000]

# Tier 1 (1 bit): the colour of everything that is not black.
MONOCHROME = 0xFFFFFF

# Tier 3 (8 bit): 16 greys first, then the 6x8x5 colour cube.

GREYS = [0xFF * (i + 1) // 17 for i in range(16)]
PALETTE = [(g << 16) | (g << 8) | g for g in GREYS]
for i in range(240):
    b, g, r = i % 5, (i // 5) % 8, (i // 40) % 6
    PALETTE.append((int(r * 0xFF / 5 + 0.5) << 16) | (int(g * 0xFF / 7 + 0.5) << 8)
                   | int(b * 0xFF / 4 + 0.5))


def rgb(c):
    return (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF


def delta(a, b):
    (ra, ga, ba), (rb, gb, bb) = rgb(a), rgb(b)
    return 0.2126 * (ra - rb) ** 2 + 0.7152 * (ga - gb) ** 2 + 0.0722 * (ba - bb) ** 2


def stored(color, depth=8):
    """The colour the GPU shows for a colour a program sets."""
    if depth == 1:
        return 0x000000 if color == 0 else MONOCHROME
    if depth == 4:
        return min(PALETTE4, key=lambda p: delta(color, p))
    grey = min(range(16), key=lambda i: delta(color, PALETTE[i]))
    r, g, b = rgb(color)
    cube = 16 + int(r * 5 / 0xFF + 0.5) * 40 + int(g * 7 / 0xFF + 0.5) * 5 + int(b * 4 / 0xFF + 0.5)
    if delta(PALETTE[cube], color) < delta(PALETTE[grey], color):
        return PALETTE[cube]
    return PALETTE[grey]


# ------------------------------------------------------------- font

def load_font():
    path = os.path.join(CACHE, "font.hex")
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        print("downloading the font of OpenComputers ...")
        urllib.request.urlretrieve(FONT_URL, path)
    glyphs = {}
    with open(path, encoding="ascii") as f:
        for line in f:
            code, _, bits = line.strip().partition(":")
            if bits:
                glyphs[int(code, 16)] = bits
    return glyphs


FONT = None


def glyph(ch):
    """16 rows of 8 bits for a character; unknown ones as '?'."""
    bits = FONT.get(ord(ch)) or FONT.get(ord("?"))
    if len(bits) != 32:              # wide glyph: take the left half
        bits = "".join(bits[i * 4:i * 4 + 2] for i in range(16))
    return [int(bits[i * 2:i * 2 + 2], 16) for i in range(16)]


# ------------------------------------------------------------- files
# Every file of every package, at the place package.cfg installs it to.

def installed_files(lua):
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


# ------------------------------------------------------------- one shot

LUA_OPENOS = r'''
local py = ...
local W, H, DEPTH = py.width, py.height, py.depth

-- the GPU: a grid of cells {char, fg, bg}
local cells, fg, bg = {}, py.stored(0xFFFFFF), py.stored(0x000000)
local function clear()
  for y = 1, H do
    cells[y] = {}
    for x = 1, W do cells[y][x] = {" ", fg, bg} end
  end
end
clear()
local function put(x, y, ch)
  if x >= 1 and x <= W and y >= 1 and y <= H then
    cells[y][x] = {ch, fg, bg}
  end
end
local gpu = {}
function gpu.getResolution() return W, H end
function gpu.maxResolution() return W, H end
function gpu.setResolution() return false end -- the picture keeps its size
function gpu.getDepth() return DEPTH end
function gpu.maxDepth() return DEPTH end
function gpu.setDepth() return DEPTH end -- the picture keeps its tier
function gpu.getForeground() return fg, false end
function gpu.getBackground() return bg, false end
function gpu.setForeground(c) local old = fg; fg = py.stored(c); return old, false end
function gpu.setBackground(c) local old = bg; bg = py.stored(c); return old, false end
function gpu.set(x, y, s, vertical)
  local i = 0
  for _, code in utf8.codes(s) do
    if vertical then put(x, y + i, utf8.char(code)) else put(x + i, y, utf8.char(code)) end
    i = i + 1
  end
  return true
end
function gpu.fill(x, y, w, h, ch)
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do put(xx, yy, ch) end
  end
  return true
end
function gpu.get(x, y)
  local c = cells[y] and cells[y][x]
  if c then return c[1], c[2], c[3] end
end
function gpu.copy(x, y, w, h, tx, ty)
  local copy = {}
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do
      copy[#copy + 1] = {xx + tx, yy + ty, cells[yy] and cells[yy][xx]}
    end
  end
  for _, c in ipairs(copy) do
    if c[3] and cells[c[2]] and c[1] >= 1 and c[1] <= W then cells[c[2]][c[1]] = c[3] end
  end
  return true
end

-- the screen as text, colours and characters, for Python
local function snapshot()
  local rows = {}
  for y = 1, H do
    local row = {}
    for x = 1, W do row[x] = cells[y][x] end
    rows[y] = row
  end
  py.snapshot(rows)
end

-- OpenOS libraries the ui library and its programs use
local unicode = {
  char = utf8.char,
  len = function(s) return utf8.len(s) or #s end,
  sub = function(s, i, j)
    local n = utf8.len(s) or #s
    i = i or 1; j = j or n
    if i < 0 then i = math.max(n + i + 1, 1) end
    if j < 0 then j = n + j + 1 end
    if i > j then return "" end
    local a = utf8.offset(s, i) or (#s + 1)
    local b = (utf8.offset(s, j + 1) or (#s + 1)) - 1
    return s:sub(a, b)
  end,
  wlen = function(s) return utf8.len(s) or #s end,
  isWide = function() return false end,
  upper = string.upper, lower = string.lower,
}
local serialization = {
  unserialize = function(s)
    local f = load("return " .. s, "=data", "t", {})
    if f then local ok, v = pcall(f); if ok then return v end end
  end,
  serialize = function() error("serialize is not imitated") end,
}

-- events: before each wait, the screen is as the program left it
local function findText(text)
  for y = 1, H do
    local line = {}
    for x = 1, W do line[x] = cells[y][x][1] end
    local s = table.concat(line)
    local at = s:find(text, 1, true)
    if at then return utf8.len(s:sub(1, at - 1)) + 1, y end
  end
end
local event = {}
function event.pull()
  local step = py.next_event()
  if step == nil then snapshot(); return "key_down", "keyboard", 0, 0 end
  if step.kind == "shot" then snapshot(); return event.pull() end
  local x, y = step.x, step.y
  if step.text then
    x, y = findText(step.text)
    if not x then error("text to click not on the screen: " .. step.text) end
  end
  return "touch", "screen", x, y, 0
end

local modules = {
  component = {gpu = gpu, isAvailable = function(n) return n == "gpu" end},
  computer = {uptime = function() return 0 end}, -- time stands still
  event = event,
  term = {clear = function() end, isAvailable = function() return true end},
  unicode = unicode,
  serialization = serialization,
  filesystem = {
    path = function(p) return (p:match("^(.*/)[^/]*$")) or "" end,
    makeDirectory = function() return nil, "read only" end,
    exists = function(p) return py.file(p) ~= nil end,
  },
}

-- files: what the packages install, read from the repository
local realOpen = io.open
io.open = function(path, mode)
  if mode and mode:find("[wa]") then return nil, "read only" end
  local real = py.file(path)
  if not real then return nil, path .. ": no such file" end
  return realOpen(real, mode)
end
local loaded = {}
require = function(name)
  if loaded[name] ~= nil then return loaded[name] end
  if modules[name] then return modules[name] end
  local real = py.file("/usr/lib/" .. name:gsub("%.", "/") .. ".lua")
  if not real then error("module not found: " .. name) end
  local chunk = assert(loadfile(real))
  loaded[name] = chunk(name) or true
  return loaded[name]
end

return function(before, program, ...)
  if before then assert(load(before, "=before"))() end
  local real = assert(py.file(program), "program not found: " .. program)
  assert(loadfile(real))(...)
end
'''


def run_shot(shot, tier=None):
    lua = LuaRuntime(unpack_returned_tuples=True)
    files = installed_files(lua)
    if shot.get("themes"):            # /etc/pk/theme.cfg, as D24 describes it
        os.makedirs(CACHE, exist_ok=True)
        choice = os.path.join(CACHE, "theme.cfg")
        with open(choice, "w", encoding="utf-8") as f:
            f.write("{ use = { " + ", ".join(f'"{t}"' for t in shot["themes"]) + " } }")
        files["/etc/pk/theme.cfg"] = choice
    depth, (max_w, max_h) = TIERS[tier or shot.get("tier", 3)]
    width, height = shot.get("size", (max_w, max_h))
    width, height = min(width, max_w), min(height, max_h)
    steps = list(shot.get("steps", []))
    frames = []

    def next_event():
        if not steps:
            return None
        step = steps.pop(0)
        if step == "shot":
            return lua.table_from({"kind": "shot"})
        if isinstance(step, str):
            return lua.table_from({"kind": "click", "text": step})
        return lua.table_from({"kind": "click", "x": step[0], "y": step[1]})

    def snapshot(rows):
        frames.append([[(rows[y][x][1], rows[y][x][2], rows[y][x][3])
                        for x in range(1, width + 1)] for y in range(1, height + 1)])

    py = lua.table_from({
        "width": width, "height": height, "depth": depth,
        "stored": lambda c: stored(c, depth),
        "file": lambda p: files.get(p),
        "next_event": next_event,
        "snapshot": snapshot,
    })
    start = lua.execute(LUA_OPENOS, py)
    start(shot.get("before"), shot["program"], *shot.get("args", []))
    return frames


def crop(frame, margin=2):
    """Only the part that differs from the empty screen (the colour of
    the bottom right cell), with a margin of empty cells around it, also
    where the program drew up to the edge of the screen."""
    empty_cell = (" ", frame[-1][-1][1], frame[-1][-1][2])
    width = len(frame[0])
    pad_rows = margin // 2
    frame = ([[empty_cell] * (width + 2 * margin) for _ in range(pad_rows)]
             + [[empty_cell] * margin + row + [empty_cell] * margin for row in frame]
             + [[empty_cell] * (width + 2 * margin) for _ in range(pad_rows)])
    used = [(x, y) for y, row in enumerate(frame) for x, (ch, fg, bg) in enumerate(row)
            if bg != empty_cell[2] or ch != " "]
    if not used:
        return frame
    x0, x1 = min(x for x, _ in used) - margin, max(x for x, _ in used) + 1 + margin
    y0, y1 = min(y for _, y in used) - pad_rows, max(y for _, y in used) + 1 + pad_rows
    return [row[x0:x1] for row in frame[y0:y1]]


def draw(frame, path):
    height, width = len(frame), len(frame[0])
    img = Image.new("RGB", (width * 8, height * 16))
    px = img.load()
    for y, row in enumerate(frame):
        for x, (ch, fg, bg) in enumerate(row):
            rows = glyph(ch)
            f, b = rgb(fg), rgb(bg)
            for gy, bits in enumerate(rows):
                for gx in range(8):
                    px[x * 8 + gx, y * 16 + gy] = f if bits & (0x80 >> gx) else b
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def main():
    global FONT
    FONT = load_font()
    wanted = sys.argv[1:]
    tier = None
    if wanted[:1] == ["--tier"]:
        if len(wanted) < 2 or wanted[1] not in ("1", "2", "3"):
            raise SystemExit("--tier needs 1, 2 or 3")
        tier, wanted = int(wanted[1]), wanted[2:]
    for shot in SHOTS:
        if wanted and not any(shot["name"].startswith(w) for w in wanted):
            continue
        try:
            frames = run_shot(shot, tier)
        except Exception as e:
            if not tier:
                raise
            # on a smaller tier a click may find nothing: skip, go on
            print(f"{shot['name']}: skipped on tier {tier}: {str(e).splitlines()[0]}")
            continue
        outputs = shot["out"] if isinstance(shot["out"], list) else [shot["out"]]
        if len(frames) < len(outputs):
            raise SystemExit(f"{shot['name']}: {len(frames)} frames, {len(outputs)} pictures asked")
        # the last frames, one per picture
        for frame, out in zip(frames[-len(outputs):], outputs):
            if tier:
                out = os.path.relpath(os.path.join(CACHE, f"tier{tier}", os.path.basename(out)), REPO)
            path = os.path.join(REPO, out)
            draw(crop(frame) if shot.get("crop") else frame, path)
            print(f"{shot['name']}: {out}")


if __name__ == "__main__":
    main()
