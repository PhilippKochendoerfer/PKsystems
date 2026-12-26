-- pk.ui.shape: filled areas with rounded corners.
--
-- A braille character has 2x4 dots per cell; in OC they look like solid
-- square pixels (seen in Ocelot). So a cell of 8x16 pixels is 2x4 "dots"
-- of 4x4 pixels. A rounded area is worked out per dot: cells fully inside
-- are filled, cells partly inside get the matching braille character
-- (foreground = fill colour, background = the colour behind).
--
-- Radius, in dots:
--   "small" = 2, "medium" = 4, "large" = 8, "full" = as round as possible
--   or a number. Always limited to half the shorter side.
-- Small radii look alike (2 and 3 remove the same dot, seen in Ocelot),
-- hence the named steps.
-- One row tall: four dots of height are too few for a curve, so every
-- radius takes off just the outer corner dots (a button with rounded
-- corners). Only "full" gives the font's half circles ◖ ◗ (a pill).

local unicode = require("unicode")

local M = {}

M.RADIUS = {small = 2, medium = 4, large = 8, full = math.huge}

-- bit of the dot in column c (0..1), row r (0..3) of a braille character
local BIT = {
  [0] = {[0] = 0x01, 0x02, 0x04, 0x40},
  [1] = {[0] = 0x08, 0x10, 0x20, 0x80},
}

-- A radius option as a number of dots, or nil for square corners.
function M.radiusOf(v)
  if v == nil or v == false then return nil end
  if type(v) == "number" then return v end
  local r = M.RADIUS[v]
  if not r then error("unknown radius: " .. tostring(v), 0) end
  return r
end

-- Is the dot (dx, dy) inside a rounded rectangle of W x H dots with
-- corner radius r?
local function inside(dx, dy, W, H, r)
  local px, py = dx + 0.5, dy + 0.5
  local cx = math.max(r, math.min(px, W - r))
  local cy = math.max(r, math.min(py, H - r))
  return (px - cx) ^ 2 + (py - cy) ^ 2 <= r * r
end

-- The cell at (cx, cy) of the shape: a braille character, a space for
-- "fully outside", or nil for "fully inside".
local function cell(cx, cy, W, H, r)
  local bits, all = 0, true
  for c = 0, 1 do
    for row = 0, 3 do
      if inside(cx * 2 + c, cy * 4 + row, W, H, r) then
        bits = bits + BIT[c][row]
      else
        all = false
      end
    end
  end
  if all then return nil end
  if bits == 0 then return " " end
  return unicode.char(0x2800 + bits)
end

-- Fill x, y, w, h with color; with radius r (dots, or nil) the corners
-- are rounded and show behind outside the curve.
function M.fill(gpu, x, y, w, h, r, color, behind)
  if w <= 0 or h <= 0 then return end
  gpu.setBackground(color)
  gpu.fill(x, y, w, h, " ")
  if not r then return end
  local pill = h == 1 and r == M.RADIUS.full
  local W, H = w * 2, h * 4
  r = math.min(r, W / 2, H / 2)
  if r < 2 then return end                 -- r = 1 removes no dot

  gpu.setForeground(color)
  gpu.setBackground(behind)
  if pill then                             -- one row, "full": half circles
    if w >= 2 then
      gpu.set(x, y, "◖")
      gpu.set(x + w - 1, y, "◗")
    end
    return
  end

  -- only the cells near the four corners can be partly outside
  local cw = math.min(w, math.ceil(r / 2))
  local ch = math.min(h, math.ceil(r / 4))
  local cols, rows = {}, {}
  for i = 0, cw - 1 do cols[i] = true; cols[w - 1 - i] = true end
  for i = 0, ch - 1 do rows[i] = true; rows[h - 1 - i] = true end
  for cy in pairs(rows) do
    for cx in pairs(cols) do
      local char = cell(cx, cy, W, H, r)
      if char then gpu.set(x + cx, y + cy, char) end
    end
  end
end

return M
