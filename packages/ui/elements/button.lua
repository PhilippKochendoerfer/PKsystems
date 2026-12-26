-- pk.ui.elements.button: a coloured block with its label in the middle.
--   ui.button(label, onClick, options)
--   options.variant  how it looks, from the theme: "default", "primary",
--                    "danger", "neutral"
--   options.padding  space around the label, like for containers;
--                    default from the theme ({0, 1}). {1, 2} gives a 3 rows
--                    tall button, easy to hit on touch screens.
--   options.bg       background colour (number or colour name); default
--                    from the variant
--   options.fg       label colour; default from the variant (not
--                    inherited: the button has its own background)
--   options.radius   round corners: "small", "medium", "large", "full"
--                    or a number (see shape.lua); on a one row button
--                    every radius rounds the corners a little, only
--                    "full" gives a pill ◖ label ◗. false: square.
--                    Default from the theme ("small").
--   options.grow     a share of the free space, see text

local unicode = require("unicode")
local E = require("pk.ui.element")
local shape = require("pk.ui.shape")

local button = E.extend(E.element)
button.kind = "button"

function button:measure(theme)
  self:resolve(theme)
  self.padV, self.padH = E.paddingOf(self:get("padding"))
  self.radius = shape.radiusOf(self:get("radius"))
  self.needW = unicode.len(self.label) + 2 * self.padH
  self.needH = 1 + 2 * self.padV
end

function button:draw(gpu)
  if self.w <= 0 or self.h <= 0 then return end
  shape.fill(gpu, self.x, self.y, self.w, self.h, self.radius,
             self.bgUsed, self.behind)
  gpu.setForeground(self.fgUsed)
  gpu.setBackground(self.bgUsed)
  local label = unicode.sub(self.label, 1, self.w)
  local lx = self.x + math.floor((self.w - unicode.len(label)) / 2)
  local ly = self.y + math.floor((self.h - 1) / 2)
  gpu.set(lx, ly, label)
end

function button:sameOwn(old)
  return E.sameRect(self, old) and self.label == old.label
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
  return setmetatable({
    label = tostring(label),
    onClick = onClick,
    opts = options,
    grow = E.growOf(options.grow, 3),
  }, button)
end

return {proto = button, new = new}
