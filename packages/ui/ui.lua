-- pk.ui: build GUIs from a description instead of drawing commands.
--
-- Prototype step 6a: describe -> measure -> place -> draw, react to clicks
-- on buttons and redraw only what changed. Containers have a box model
-- (border, padding, gap), align their children and share free space with
-- children that grow. Draws on the screen like any OpenOS program (D21).
--
-- Every kind of element is a prototype: a table with its own functions
-- (measure, place, draw, ...). Elements find these functions through
-- their metatable. Prototypes inherit from each other:
--
--   element                 defaults for everything
--    ├─ spacer
--    ├─ text
--    ├─ button
--    └─ container           (abstract: children, box model, layout)
--        ├─ column
--        │   └─ screen
--        └─ row

local component = require("component")
local event = require("event")
local term = require("term")
local unicode = require("unicode")

local ui = {}

local FG, BG = 0xFFFFFF, 0x000000
local BUTTON_FG, BUTTON_BG = 0xFFFFFF, 0x33AA55

-- Border styles: corners top-left, top-right, bottom-left, bottom-right,
-- then the top line, the vertical line and optionally the bottom line
-- (default: same as the top line).
-- block uses half blocks at top and bottom: a cell is about twice as tall
-- as it is wide, so a half block is as thick as a full block at the side.
local BORDERS = {
  single = {"┌", "┐", "└", "┘", "─", "│"},
  double = {"╔", "╗", "╚", "╝", "═", "║"},
  thick  = {"┏", "┓", "┗", "┛", "━", "┃"},
  round  = {"╭", "╮", "╰", "╯", "─", "│"},
  block  = {"▄", "▄", "▀", "▀", "▄", "█", "▀"},
}

local ALIGN = {start = true, center = true, ["end"] = true, stretch = true}

---------------------------------------------------------------- prototypes
-- extend(parent) makes a new prototype that inherits from parent: what it
-- does not define itself is looked up in parent.

local function extend(parent)
  local proto = setmetatable({}, {__index = parent})
  proto.__index = proto
  return proto
end

local function redraw(old, new, toClear, toDraw)
  if old then toClear[#toClear + 1] = old end
  toDraw[#toDraw + 1] = new
end

-- Walk the old and the new description side by side. The same place in
-- the tree means "the same element". A different kind of element there
-- is always redrawn; otherwise the new element decides.
local function compare(old, new, toClear, toDraw)
  if not old or old.kind ~= new.kind then
    return redraw(old, new, toClear, toDraw)
  end
  new:compare(old, toClear, toDraw)
end

local function sameRect(a, b)
  return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

---------------------------------------------------------------- element
-- Defaults for every element. A new kind of element only defines what is
-- different.

local element = {kind = "element", grow = 0}
element.__index = element

-- pass 1, from the inside out: how much space do I need?
function element:measure()
  self.needW, self.needH = 0, 0
end

-- pass 2, from the outside in: this is my rectangle.
function element:place(x, y, w, h)
  self.x, self.y = x, y
  self.w, self.h = math.max(0, w), math.max(0, h)
end

-- Draw myself into my rectangle, nothing outside it.
function element:draw(gpu)
end

-- Is what I draw myself the same as in the old version?
function element:sameOwn(old)
  return sameRect(self, old)
end

-- Compare with the old version at the same place: redraw if my own part
-- changed.
function element:compare(old, toClear, toDraw)
  if not self:sameOwn(old) then redraw(old, self, toClear, toDraw) end
end

-- The element under the mouse that reacts to clicks, or nil.
function element:find(x, y)
  return nil
end

-- How many elements draw something (for ui.debug).
function element:countDrawing()
  return 1
end

---------------------------------------------------------------- options

local function paddingOf(p)
  if type(p) == "number" then return p, p end
  if type(p) == "table" then return p[1] or 0, p[2] or p[1] or 0 end
  return 0, 0
end

-- level: where error() points to, so the message names the app's line
local function growOf(g, level)
  if g == nil then return 0 end
  if type(g) ~= "number" or g < 0 then
    error("grow must be a number >= 0, got " .. tostring(g), level)
  end
  return g
end

---------------------------------------------------------------- spacer
-- Empty space that takes the free space, e.g. to push a button to the
-- right end of a row.

local spacer = extend(element)
spacer.kind = "spacer"

function spacer:countDrawing()
  return 0
end

function ui.spacer(grow)
  return setmetatable({grow = growOf(grow or 1, 3)}, spacer)
end

---------------------------------------------------------------- text
--   options.grow  a share of the free space in the direction of the
--                 container; two children with grow = 1 get half each

local text = extend(element)
text.kind = "text"

function text:measure()
  self.needW, self.needH = unicode.len(self.text), 1
end

function text:draw(gpu)
  if self.w <= 0 or self.h <= 0 then return end
  gpu.setForeground(FG)
  gpu.setBackground(BG)
  gpu.set(self.x, self.y, unicode.sub(self.text, 1, self.w))
end

function text:sameOwn(old)
  return sameRect(self, old) and self.text == old.text
end

function ui.text(s, options)
  options = options or {}
  return setmetatable({text = tostring(s), grow = growOf(options.grow, 3)}, text)
end

---------------------------------------------------------------- button
-- A coloured block with its label in the middle.
--   options.padding  space around the label, like for containers;
--                    default {0, 1}. {1, 2} gives a 3 rows tall button,
--                    easy to hit on touch screens.
--   options.color    background colour, default green
--   options.grow     see text

local button = extend(element)
button.kind = "button"

function button:measure()
  self.needW = unicode.len(self.label) + 2 * self.padH
  self.needH = 1 + 2 * self.padV
end

function button:draw(gpu)
  if self.w <= 0 or self.h <= 0 then return end
  gpu.setForeground(BUTTON_FG)
  gpu.setBackground(self.color)
  gpu.fill(self.x, self.y, self.w, self.h, " ")
  local label = unicode.sub(self.label, 1, self.w)
  local lx = self.x + math.floor((self.w - unicode.len(label)) / 2)
  local ly = self.y + math.floor((self.h - 1) / 2)
  gpu.set(lx, ly, label)
end

function button:sameOwn(old)
  return sameRect(self, old) and self.label == old.label
     and self.color == old.color
end

function button:find(x, y)
  if x >= self.x and x < self.x + self.w and y >= self.y and y < self.y + self.h then
    return self
  end
end

function ui.button(label, onClick, options)
  options = options or {}
  local el = {label = tostring(label), onClick = onClick}
  el.padV, el.padH = paddingOf(options.padding or {0, 1})
  el.color = options.color or BUTTON_BG
  el.grow = growOf(options.grow, 3)
  return setmetatable(el, button)
end

---------------------------------------------------------------- container
-- Abstract: the common part of column, row and screen. Takes one table:
-- the children in its list part, the options as named fields, e.g.
--   ui.column { padding = {1, 2}, gap = 1, border = "round", title = "Hi",
--     ui.text("a"), ui.text("b") }
--
--   gap      space between children (row: default 1, column: default 0)
--   padding  space inside the border: a number for all sides, or
--            {vertical, horizontal}, because a cell is about twice as tall
--            as it is wide
--   border   "single", "double", "thick", "round" or "block";
--            takes one cell per side
--   title    text in the top border (needs a border)
--   align    how children lie across the direction of the container
--            (column: left/right, row: top/bottom):
--            "start" (default), "center", "end" or "stretch" (as wide or
--            as tall as the container)
--   grow     see text

local container = extend(element)
container.kind = "container"
container.vertical = true       -- column: down; row: right

-- Space kept around the children: border plus padding.
function container:insets()
  local b = self.border and 1 or 0
  return b + self.padV, b + self.padH     -- top/bottom, left/right
end

-- Containers ask their children first.
function container:measure()
  local w, h = 0, 0
  for i, child in ipairs(self.children) do
    child:measure()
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
function container:place(x, y, w, h)
  element.place(self, x, y, w, h)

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
      child:place(cx + offset, pos, c, m)
    else
      child:place(pos, cy + offset, m, c)
    end
    pos = pos + m + self.gap
  end
end

function container:drawBorder(gpu)
  local s = BORDERS[self.border]
  local w, h = self.w, self.h
  if w < 2 or h < 2 then return end
  gpu.setForeground(FG)
  gpu.setBackground(BG)
  gpu.set(self.x, self.y, s[1] .. string.rep(s[5], w - 2) .. s[2])
  gpu.set(self.x, self.y + h - 1, s[3] .. string.rep(s[7] or s[5], w - 2) .. s[4])
  if h > 2 then
    local side = string.rep(s[6], h - 2)
    gpu.set(self.x, self.y + 1, side, true)              -- true: vertical
    gpu.set(self.x + w - 1, self.y + 1, side, true)
  end
  if self.title and w > 4 then
    gpu.set(self.x + 1, self.y, unicode.sub(" " .. self.title .. " ", 1, w - 2))
  end
end

function container:draw(gpu)
  if self.border then self:drawBorder(gpu) end
  for _, child in ipairs(self.children) do
    child:draw(gpu)
  end
end

function container:sameOwn(old)
  return sameRect(self, old) and self.border == old.border
     and self.title == old.title
end

-- A container with a border draws something itself. If its own part
-- changed, it is cleared and drawn again together with all its children,
-- because clearing its rectangle also wipes its children. Otherwise the
-- container stays and only its children are compared.
function container:compare(old, toClear, toDraw)
  if (old.border or self.border) and not self:sameOwn(old) then
    return redraw(old, self, toClear, toDraw)
  end
  for i, child in ipairs(self.children) do
    compare(old.children[i], child, toClear, toDraw)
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
  local n = self.border and 1 or 0
  for _, child in ipairs(self.children) do n = n + child:countDrawing() end
  return n
end

local function newContainer(proto, t, defaultGap)
  local el = {children = {}}
  for i, child in ipairs(t) do el.children[i] = child end
  el.gap = t.gap or defaultGap
  el.padV, el.padH = paddingOf(t.padding)
  if t.border ~= nil and not BORDERS[t.border] then
    error("unknown border style: " .. tostring(t.border), 3)
  end
  el.border = t.border
  el.title = t.title and tostring(t.title)
  if t.align ~= nil and not ALIGN[t.align] then
    error("unknown align: " .. tostring(t.align), 3)
  end
  el.align = t.align or "start"
  el.grow = growOf(t.grow, 4)
  return setmetatable(el, proto)
end

---------------------------------------------------------------- column, row

local column = extend(container)
column.kind = "column"

local row = extend(container)
row.kind = "row"
row.vertical = false

function ui.column(t)
  return newContainer(column, t, 0)
end

function ui.row(t)
  return newContainer(row, t, 1)
end

---------------------------------------------------------------- screen
-- The outermost element of an app: always fills the whole screen and lays
-- out its children like a column. Only needed to set something for the
-- whole app; otherwise ui.run wraps the app's element in a default screen.
--   title    the app's name (later shown by a window manager)

local screen = extend(column)
screen.kind = "screen"

function screen:measure(isRoot)
  if not isRoot then
    error("ui.screen must be the outermost element", 0)
  end
  column.measure(self)
end

function ui.screen(t)
  return newContainer(screen, t, 0)
end

---------------------------------------------------------------- redraw
-- First clear all old places, then draw all new ones, so clearing never
-- wipes out something that was just drawn. Returns how many drawing
-- elements were redrawn and how many there are.

local function clear(gpu, el)
  if el.w > 0 and el.h > 0 then
    gpu.setBackground(BG)
    gpu.fill(el.x, el.y, el.w, el.h, " ")
  end
end

local function drawChanges(gpu, old, new)
  local toClear, toDraw = {}, {}
  compare(old, new, toClear, toDraw)
  for _, el in ipairs(toClear) do clear(gpu, el) end
  local redrawn = 0
  for _, el in ipairs(toDraw) do
    el:draw(gpu)
    redrawn = redrawn + el:countDrawing()
  end
  return redrawn, new:countDrawing()
end

---------------------------------------------------------------- run
-- Ask the app for its description, then measure and place it. The
-- outermost element is always a screen that fills the whole area; if the
-- app gives something else, it is wrapped in a default screen.

local function build(view, w, h)
  local root = view()
  if root.kind ~= "screen" then root = ui.screen { root } end
  root:measure(true)
  root:place(1, 1, w, h)
  return root
end

-- First frame: clear the screen and draw everything.

local function drawAll(gpu, root, w, h)
  gpu.setBackground(BG)
  gpu.fill(1, 1, w, h, " ")
  root:draw(gpu)
end

-- Development aid: with ui.debug = true, the bottom right corner shows
-- how many elements the last click redrew.

ui.debug = false

local function showDebug(gpu, w, h, redrawn, total)
  local s = string.format(" redrawn %d of %d ", redrawn, total)
  gpu.setForeground(0x000000)
  gpu.setBackground(0xFFCC00)
  gpu.set(math.max(1, w - #s + 1), h, s)
end

-- Draw, then wait for events: a click on a button calls its function and
-- redraws what changed; any key quits.

function ui.run(view)
  local gpu = component.gpu
  local w, h = gpu.getResolution()
  local oldFG, oldBG = gpu.getForeground(), gpu.getBackground()

  local ok, err = pcall(function()
    local root = build(view, w, h)
    drawAll(gpu, root, w, h)
    while true do
      local name, _, x, y = event.pull()
      if name == "touch" then
        -- precise mode (tier 3) can deliver fractions: round down
        local hit = root:find(math.floor(x), math.floor(y))
        if hit and hit.onClick then
          hit.onClick()
          local new = build(view, w, h)
          local redrawn, total = drawChanges(gpu, root, new)
          root = new
          if ui.debug then showDebug(gpu, w, h, redrawn, total) end
        end
      elseif name == "key_down" then
        break
      end
    end
  end)

  gpu.setForeground(oldFG)
  gpu.setBackground(oldBG)
  term.clear()
  if not ok then error(err, 0) end
end

return ui
