-- pk.ui.elements.text: one line of text, normal or big.
--   ui.text(s, options)
--   options.variant  from the theme: "default", "muted" (less important),
--                    "title" (big)
--   options.size     "normal" (the font of the screen, 1 row) or big text
--                    drawn from pixels (see font.lua):
--                      "large"  2 rows, 3 cells per character
--                      "huge"   4 rows, 6 cells per character
--                      "giant"  8 rows, 12 cells per character
--                    Default from the theme ("normal").
--   options.fg       text colour, a number or a colour name of the theme;
--                    default: inherited from the parent
--   options.bg       background colour; default: inherited. If set, the
--                    whole rectangle of the text is filled with it.
--   options.grow     a share of the free space in the direction of the
--                    container; two children with grow = 1 get half each

local unicode = require("unicode")
local E = require("pk.ui.element")

local SIZES = {normal = true, large = true, huge = true, giant = true}

local text = E.extend(E.element)
text.kind = "text"

function text:measure(theme)
  self:resolve(theme)
  self.size = self:get("size") or "normal"
  if not SIZES[self.size] then
    error("unknown text size: " .. tostring(self.size), 0)
  end
  if self.size == "normal" then
    self.rows = {self.text}
  else
    -- loaded only when big text is used, so small apps do not pay for it
    self.rows = require("pk.ui.font").render(self.text, self.size)
  end
  self.needW, self.needH = unicode.len(self.rows[1]), #self.rows
end

function text:draw(gpu)
  if self.w <= 0 or self.h <= 0 then return end
  gpu.setForeground(self.fgUsed)
  gpu.setBackground(self.bgUsed)
  if self.bg then gpu.fill(self.x, self.y, self.w, self.h, " ") end
  for i = 1, math.min(#self.rows, self.h) do
    gpu.set(self.x, self.y + i - 1, unicode.sub(self.rows[i], 1, self.w))
  end
end

function text:sameOwn(old)
  return E.sameRect(self, old) and self.text == old.text
     and self.size == old.size and self:sameColors(old)
end

local function new(s, options)
  options = options or {}
  if options.size ~= nil and not SIZES[options.size] then
    error("unknown text size: " .. tostring(options.size), 2)
  end
  return setmetatable({
    text = tostring(s),
    opts = options,
    grow = E.growOf(options.grow, 3),
  }, text)
end

return {proto = text, new = new}
