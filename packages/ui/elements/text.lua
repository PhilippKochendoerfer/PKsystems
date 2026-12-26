-- pk.ui.elements.text: one line of text.
--   ui.text(s, options)
--   options.fg    text colour, a number or a colour name of the theme;
--                 default: inherited from the parent
--   options.bg    background colour; default: inherited. If set, the
--                 whole rectangle of the text is filled with it.
--   options.grow  a share of the free space in the direction of the
--                 container; two children with grow = 1 get half each

local unicode = require("unicode")
local E = require("pk.ui.element")

local text = E.extend(E.element)
text.kind = "text"

function text:measure(theme)
  self:resolve(theme)
  self.needW, self.needH = unicode.len(self.text), 1
end

function text:draw(gpu)
  if self.w <= 0 or self.h <= 0 then return end
  gpu.setForeground(self.fgUsed)
  gpu.setBackground(self.bgUsed)
  if self.bg then gpu.fill(self.x, self.y, self.w, self.h, " ") end
  gpu.set(self.x, self.y, unicode.sub(self.text, 1, self.w))
end

function text:sameOwn(old)
  return E.sameRect(self, old) and self.text == old.text
     and self:sameColors(old)
end

local function new(s, options)
  options = options or {}
  return setmetatable({
    text = tostring(s),
    opts = options,
    grow = E.growOf(options.grow, 3),
  }, text)
end

return {proto = text, new = new}
