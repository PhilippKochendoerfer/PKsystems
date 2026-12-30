-- pk.ui.layout.container: abstract, the common part of column, row and
-- screen: children, box model and layout. Apps do not use it directly.
--
-- Containers take one table: the children in its list part, the options
-- as named fields, e.g.
--   ui.column { padding = {1, 2}, gap = 1, border = "round", title = "Hi",
--     ui.text("a"), ui.text("b") }
--
--   gap      space between children; default from the theme
--            (row: 1, column: 0)
--   padding  space inside the border; default from the theme (0).
--            A number for all sides, or
--            {vertical, horizontal}, because a cell is about twice as tall
--            as it is wide
--   border   lines: "single", "double", "thick", "round";
--            half blocks: "full" (thick), "half" (thin);
--            takes one cell per side; default from the theme (none).
--            Lines suit containers without bg; half blocks lie flush
--            against a filled area.
--   radius   round corners: "sm", "md", "lg", "full" or a
--            number (see shape.lua). With a half block border its corners
--            get round; without a border, a filled container (bg) gets
--            round corners. Line borders ignore it ("round" is round).
--   title    text in the top border (needs a border)
--   fg       text and border colour, a number or a colour name of the
--            theme; default: theme, otherwise inherited from the parent
--   bg       background colour, fills the whole rectangle; default:
--            theme, otherwise inherited (nothing is filled)
--   align    how children lie across the direction of the container
--            (column: left/right, row: top/bottom):
--            "start" (default), "center", "end" or "stretch" (as wide or
--            as tall as the container)
--   grow     a share of the free space, see text
--
-- Every option may give a value per breakpoint, e.g.
-- padding = { base = 0, md = {1, 2} } (D29). Any element may have
-- visibleFrom = "md" or hiddenFrom = "md"; a hidden child takes no space.

local unicode = require("unicode")
local E = require("pk.ui.element")
local shape = require("pk.ui.shape")

local element, extend = E.element, E.extend

-- Border styles: corners (tl, tr, bl, br), lines (top, bottom, left,
-- right). round: braille corners used when the container has a radius.
-- outer = true: the empty part of the border cells lies outside the
-- container, so it gets the colour behind the container.
-- full and half use half blocks at top and bottom: a cell is about twice
-- as tall as it is wide, so a half block is as thick as a full block at
-- the side (full) or twice as thick as a half block at the side (half).
local BORDERS = {
  single = {tl = "┌", tr = "┐", bl = "└", br = "┘",
            top = "─", bottom = "─", left = "│", right = "│"},
  double = {tl = "╔", tr = "╗", bl = "╚", br = "╝",
            top = "═", bottom = "═", left = "║", right = "║"},
  thick  = {tl = "┏", tr = "┓", bl = "┗", br = "┛",
            top = "━", bottom = "━", left = "┃", right = "┃"},
  round  = {tl = "╭", tr = "╮", bl = "╰", br = "╯",
            top = "─", bottom = "─", left = "│", right = "│"},
  full   = {tl = "▄", tr = "▄", bl = "▀", br = "▀",
            top = "▄", bottom = "▀", left = "█", right = "█", outer = true,
            round = {tl = "⣠", tr = "⣄", bl = "⠙", br = "⠋"}},
  half   = {tl = "▗", tr = "▖", bl = "▝", br = "▘",
            top = "▄", bottom = "▀", left = "▐", right = "▌", outer = true,
            round = {tl = "⢀", tr = "⡀", bl = "⠈", br = "⠁"}},
}

local ALIGN = {start = true, center = true, ["end"] = true, stretch = true}

local container = extend(element)
container.kind = "container"
container.vertical = true       -- column: down; row: right

-- Space kept around the children: border plus padding.
function container:insets()
  local b = self.border and 1 or 0
  return b + self.padV, b + self.padH     -- top/bottom, left/right
end

-- Options that can come from the theme are looked up here; then the
-- container asks its children first.
function container:measure(theme)
  self:resolve(theme)
  self.gap = self:get("gap") or 0
  self.padV, self.padH = E.paddingOf(self:get("padding"))
  self.border = self:get("border")
  if self.border ~= nil and not BORDERS[self.border] then
    error("unknown border style: " .. tostring(self.border), 0)
  end
  self.radius = shape.radiusOf(self:get("radius"))

  local shown = {}                                     -- without hidden ones
  for _, child in ipairs(self.children) do
    if E.visible(child) then shown[#shown + 1] = child end
  end
  self.children = shown

  local w, h = 0, 0
  for i, child in ipairs(self.children) do
    child:measure(theme)
    local gap = i > 1 and self.gap or 0
    if self.vertical then
      w = math.max(w, child.needW)                     -- widest child
      h = h + gap + child.needH                        -- heights add up
    else
      w = w + gap + child.needW                        -- widths add up
      h = math.max(h, child.needH)                     -- tallest child
    end
  end
  local iv, ih = self:insets()
  self.needW, self.needH = w + 2 * ih, h + 2 * iv
  if self.border and self.title then                   -- "╭ title ╮"
    self.needW = math.max(self.needW, unicode.len(self.title) + 4)
  end
end

-- "main" is the direction the container lays out in, "cross" the other.
--   main:  every child gets what it needs; the free space that is left
--          goes to the children with grow, shared by their grow values.
--   cross: align decides: as much as needed at the start, center or end,
--          or the whole width/height (stretch).
-- If there is not enough space, rectangles get smaller than needed and
-- drawing cuts the rest off.
function container:place(x, y, w, h, fg, bg)
  element.place(self, x, y, w, h, fg, bg)

  -- the content area: inside border and padding
  local iv, ih = self:insets()
  local cx, cy = x + ih, y + iv
  local cw, ch = math.max(0, self.w - 2 * ih), math.max(0, self.h - 2 * iv)
  local vertical = self.vertical
  local mainSize  = vertical and ch or cw
  local crossSize = vertical and cw or ch

  -- free space in the main direction and how it is shared
  local used, totalGrow = 0, 0
  for i, child in ipairs(self.children) do
    used = used + (vertical and child.needH or child.needW)
    if i > 1 then used = used + self.gap end
    totalGrow = totalGrow + child.grow
  end
  local free = math.max(0, mainSize - used)
  local given, lastGrower = 0, nil
  local extra = {}
  for i, child in ipairs(self.children) do
    if child.grow > 0 then
      extra[i] = math.floor(free * child.grow / totalGrow)
      given = given + extra[i]
      lastGrower = i
    end
  end
  if lastGrower then                                     -- rounding rest
    extra[lastGrower] = extra[lastGrower] + free - given
  end

  local pos = vertical and cy or cx                      -- main position
  local mainEnd = pos + mainSize                         -- first cell outside
  for i, child in ipairs(self.children) do
    -- main direction: what it needs plus its share, cut at the end
    local m = (vertical and child.needH or child.needW) + (extra[i] or 0)
    m = math.max(0, math.min(m, mainEnd - pos))
    -- cross direction: align
    local need = vertical and child.needW or child.needH
    local c = math.min(need, crossSize)
    local offset = 0
    if self.align == "stretch" then
      c = crossSize
    elseif self.align == "center" then
      offset = math.floor((crossSize - c) / 2)
    elseif self.align == "end" then
      offset = crossSize - c
    end
    if vertical then
      child:place(cx + offset, pos, c, m, self.fgUsed, self.bgUsed)
    else
      child:place(pos, cy + offset, m, c, self.fgUsed, self.bgUsed)
    end
    pos = pos + m + self.gap
  end
end

function container:drawBorder(gpu)
  local s = BORDERS[self.border]
  local c = (self.radius and s.round) or s               -- corners
  local w, h = self.w, self.h
  if w < 2 or h < 2 then return end
  gpu.setForeground(self.fgUsed)
  gpu.setBackground(s.outer and self.behind or self.bgUsed)
  gpu.set(self.x, self.y, c.tl .. string.rep(s.top, w - 2) .. c.tr)
  gpu.set(self.x, self.y + h - 1, c.bl .. string.rep(s.bottom, w - 2) .. c.br)
  if h > 2 then
    gpu.set(self.x, self.y + 1, string.rep(s.left, h - 2), true)  -- vertical
    gpu.set(self.x + w - 1, self.y + 1, string.rep(s.right, h - 2), true)
  end
  if self.title and w > 4 then
    gpu.set(self.x + 1, self.y, unicode.sub(" " .. self.title .. " ", 1, w - 2))
  end
end

function container:draw(gpu)
  if self.bg then
    -- without a border the area itself may have round corners
    local r = not self.border and self.radius or nil
    shape.fill(gpu, self.x, self.y, self.w, self.h, r, self.bgUsed, self.behind)
  end
  if self.border then self:drawBorder(gpu) end
  for _, child in ipairs(self.children) do
    child:draw(gpu)
  end
end

function container:sameOwn(old)
  return E.sameRect(self, old) and self.border == old.border
     and self.title == old.title and self.bg == old.bg
     and self.radius == old.radius and self:sameColors(old)
end

-- A container with a border or a background draws something itself.
-- If its own part changed, it is cleared and drawn again together with all its children,
-- because clearing its rectangle also wipes its children. Otherwise the
-- container stays and only its children are compared.
function container:compare(old, toClear, toDraw)
  local drawsItself = old.border or self.border or old.bg or self.bg
  if drawsItself and not self:sameOwn(old) then
    return E.redraw(old, self, toClear, toDraw)
  end
  for i, child in ipairs(self.children) do
    E.compare(old.children[i], child, toClear, toDraw)
  end
  for i = #self.children + 1, #old.children do           -- removed children
    toClear[#toClear + 1] = old.children[i]
  end
end

function container:find(x, y)
  for _, child in ipairs(self.children) do
    local hit = child:find(x, y)
    if hit then return hit end
  end
end

function container:countDrawing()
  local n = (self.border or self.bg) and 1 or 0
  for _, child in ipairs(self.children) do n = n + child:countDrawing() end
  return n
end

-- Make a new container of kind proto (column, row, screen) from the
-- table the app gave. Options that can come from the theme (gap,
-- padding, border, radius, fg, bg) are looked up in measure; the rest
-- belongs to the app alone.
local function new(proto, t)
  local el = {children = {}, opts = t}
  for i, child in ipairs(t) do el.children[i] = child end
  if t.border ~= nil and not BORDERS[t.border] then
    error("unknown border style: " .. tostring(t.border), 3)
  end
  el.title = t.title and tostring(t.title)
  if t.align ~= nil and not ALIGN[t.align] then
    error("unknown align: " .. tostring(t.align), 3)
  end
  el.align = t.align or "start"
  el.grow = E.growOf(t.grow, 4)
  return setmetatable(el, proto)
end

return {proto = container, new = new}
