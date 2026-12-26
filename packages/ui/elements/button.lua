-- pk.ui.elements.button: a coloured block with its label in the middle.
--   ui.button(label, onClick, options)
--   options.variant  how it looks, from the theme: "default", "primary",
--                    "danger", "neutral"
--   options.size     how tall; default from the theme ("normal"):
--                      "compact"  1 row, for lists and tool bars
--                      "normal"   half a cell above and below the label,
--                                 3 rows in the layout
--                      "large"    3 full rows, easy to hit on touch screens
--   options.padding  space around the label, like for containers; default
--                    from the theme ({0, 2}). Vertical padding adds full
--                    rows inside, on top of the size.
--   options.radius   round corners: "small", "medium", "large", "full" or
--                    a number (see shape.lua); false: square. "compact":
--                    every radius rounds the corners a little, only "full"
--                    gives a pill ◖ label ◗. "normal": the half cells get
--                    round ends, the same for every radius. Default from
--                    the theme ("small").
--   options.edge     true: a darker bottom edge, like a key; not on
--                    "compact" (no room). Default from the theme (false).
--   options.bg       background colour (number or colour name); default
--                    from the variant
--   options.fg       label colour; default from the variant (not
--                    inherited: the button has its own background)
--   options.grow     a share of the free space, see text

local unicode = require("unicode")
local E = require("pk.ui.element")
local shape = require("pk.ui.shape")

local SIZES = {compact = true, normal = true, large = true}

local button = E.extend(E.element)
button.kind = "button"

-- A darker shade of a colour, for the edge.
local function darker(c)
  local r, g, b = c // 0x10000, c // 0x100 % 0x100, c % 0x100
  local f = 0.6
  return math.floor(r * f) * 0x10000 + math.floor(g * f) * 0x100 + math.floor(b * f)
end

function button:measure(theme)
  self:resolve(theme)
  self.size = self:get("size") or "normal"
  if not SIZES[self.size] then
    error("unknown button size: " .. tostring(self.size), 0)
  end
  self.edge = self:get("edge") and self.size ~= "compact" or false
  self.padV, self.padH = E.paddingOf(self:get("padding"))
  self.radius = shape.radiusOf(self:get("radius"))
  self.needW = unicode.len(self.label) + 2 * self.padH
  self.needH = (self.size == "compact" and 1 or 3) + 2 * self.padV
end

-- "normal": a row of lower half blocks on top, full rows, a row of upper
-- half blocks below. The half blocks have the face colour in front of
-- the colour behind.
function button:drawNormal(gpu, edge)
  local x, y, w, h = self.x, self.y, self.w, self.h
  local face, round = self.bgUsed, self.radius ~= nil
  gpu.setForeground(face)
  gpu.setBackground(self.behind)
  gpu.set(x, y, (round and "⣠" or "▄") .. string.rep("▄", w - 2)
                .. (round and "⣄" or "▄"))
  gpu.setBackground(face)
  gpu.fill(x, y + 1, w, h - 2, " ")
  gpu.setForeground(edge or face)
  gpu.setBackground(self.behind)
  gpu.set(x, y + h - 1, (round and "⠙" or "▀") .. string.rep("▀", w - 2)
                        .. (round and "⠋" or "▀"))
end

function button:draw(gpu)
  local x, y, w, h = self.x, self.y, self.w, self.h
  if w <= 0 or h <= 0 then return end
  local edge = self.edge and darker(self.bgUsed)
  if self.size == "normal" and w >= 2 and h >= 3 then
    self:drawNormal(gpu, edge)
  else                                 -- compact, large, or cut too small
    shape.fill(gpu, x, y, w, h, self.radius, self.bgUsed, self.behind)
    if edge and h >= 2 and w > 2 then  -- large: lower half of the last row
      gpu.setForeground(edge)
      gpu.setBackground(self.bgUsed)
      gpu.set(x + 1, y + h - 1, string.rep("▄", w - 2))
    end
  end
  gpu.setForeground(self.fgUsed)
  gpu.setBackground(self.bgUsed)
  local label = unicode.sub(self.label, 1, w)
  gpu.set(x + math.floor((w - unicode.len(label)) / 2),
          y + math.floor((h - 1) / 2), label)
end

function button:sameOwn(old)
  return E.sameRect(self, old) and self.label == old.label
     and self.size == old.size and self.edge == old.edge
     and self.radius == old.radius and self:sameColors(old)
end

-- The whole rectangle reacts to clicks.
function button:find(x, y)
  if x >= self.x and x < self.x + self.w and y >= self.y and y < self.y + self.h then
    return self
  end
end

local function new(label, onClick, options)
  options = options or {}
  if options.size ~= nil and not SIZES[options.size] then
    error("unknown button size: " .. tostring(options.size), 2)
  end
  return setmetatable({
    label = tostring(label),
    onClick = onClick,
    opts = options,
    grow = E.growOf(options.grow, 3),
  }, button)
end

return {proto = button, new = new}
