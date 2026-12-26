-- pk.ui: build GUIs from a description instead of drawing commands.
--
-- Prototype step 5: describe -> measure -> place -> draw, react to clicks
-- on buttons and redraw only what changed. Containers have a box model
-- (border, padding, gap), align their children and share free space with
-- children that grow. Draws on the screen like any OpenOS program (D21).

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

---------------------------------------------------------------- building blocks
-- These only build tables. Nothing is measured or drawn here.
--
-- Containers take one table: the children in its list part, the options
-- as named fields, e.g.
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
--
-- Every element can take
--   grow     a share of the free space in the direction of its container.
--            Two children with grow = 1 get half of it each.

local ALIGN = {start = true, center = true, ["end"] = true, stretch = true}

local function paddingOf(p)
  if type(p) == "number" then return p, p end
  if type(p) == "table" then return p[1] or 0, p[2] or p[1] or 0 end
  return 0, 0
end

local function growOf(g, level)
  if g == nil then return 0 end
  if type(g) ~= "number" or g < 0 then
    error("grow must be a number >= 0, got " .. tostring(g), level)
  end
  return g
end

local function container(kind, t, defaultGap)
  local el = {kind = kind, children = {}}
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
  return el
end

function ui.column(t)
  return container("column", t, 0)
end

function ui.row(t)
  return container("row", t, 1)
end

-- The outermost element of an app: always fills the whole screen and lays
-- out its children like a column. Only needed to set something for the
-- whole app; otherwise ui.run wraps the app's element in a default screen.
--   title    the app's name (later shown by a window manager)
function ui.screen(t)
  return container("screen", t, 0)
end

--   options.grow  see above
function ui.text(text, options)
  options = options or {}
  return {kind = "text", text = tostring(text), grow = growOf(options.grow, 3)}
end

-- Empty space that takes the free space, e.g. to push a button to the
-- right end of a row.
function ui.spacer(grow)
  return {kind = "spacer", grow = growOf(grow or 1, 3)}
end

-- A button is a coloured block with its label in the middle.
--   options.padding  space around the label, like for containers;
--                    default {0, 1}. {1, 2} gives a 3 rows tall button,
--                    easy to hit on touch screens.
--   options.color    background colour, default green
--   options.grow     see above
function ui.button(label, onClick, options)
  options = options or {}
  local el = {kind = "button", label = tostring(label), onClick = onClick}
  el.padV, el.padH = paddingOf(options.padding or {0, 1})
  el.color = options.color or BUTTON_BG
  el.grow = growOf(options.grow, 3)
  return el
end

-- Space a container keeps around its children: border plus padding.
local function insets(el)
  local b = el.border and 1 or 0
  return b + el.padV, b + el.padH     -- top/bottom, left/right
end

---------------------------------------------------------------- pass 1: measure
-- From the inside out: every element works out how much space it needs
-- (el.needW x el.needH). Containers ask their children first.

-- A screen lays out its children like a column.
local function isVertical(el)
  return el.kind == "column" or el.kind == "screen"
end

local function measure(el, isRoot)
  if el.kind == "screen" and not isRoot then
    error("ui.screen must be the outermost element", 0)
  end
  if el.kind == "text" then
    el.needW, el.needH = unicode.len(el.text), 1
  elseif el.kind == "button" then
    el.needW = unicode.len(el.label) + 2 * el.padH
    el.needH = 1 + 2 * el.padV
  elseif el.kind == "spacer" then
    el.needW, el.needH = 0, 0
  else
    local w, h = 0, 0
    for i, child in ipairs(el.children) do
      measure(child)
      local gap = i > 1 and el.gap or 0
      if isVertical(el) then
        w = math.max(w, child.needW)                     -- widest child
        h = h + gap + child.needH                        -- heights add up
      else
        w = w + gap + child.needW                        -- widths add up
        h = math.max(h, child.needH)                     -- tallest child
      end
    end
    local iv, ih = insets(el)
    el.needW, el.needH = w + 2 * ih, h + 2 * iv
    if el.border and el.title then                       -- "╭ title ╮"
      el.needW = math.max(el.needW, unicode.len(el.title) + 4)
    end
  end
end

---------------------------------------------------------------- pass 2: place
-- From the outside in: every container decides the rectangle of each
-- child (el.x, el.y, el.w, el.h) and the child places its own children
-- inside it.
--
-- "main" is the direction a container lays out in (column: down,
-- row: right), "cross" the other one.
--   main:  every child gets what it needs; the free space that is left
--          goes to the children with grow, shared by their grow values.
--   cross: align decides: as much as needed at the start, center or end,
--          or the whole width/height (stretch).
-- If there is not enough space, rectangles get smaller than needed and
-- drawing cuts the rest off.

local function place(el, x, y, w, h)
  el.x, el.y = x, y
  el.w, el.h = math.max(0, w), math.max(0, h)
  if not el.children then return end

  -- the content area: inside border and padding
  local iv, ih = insets(el)
  local cx, cy = x + ih, y + iv
  local cw, ch = math.max(0, el.w - 2 * ih), math.max(0, el.h - 2 * iv)
  local vertical = isVertical(el)
  local mainSize  = vertical and ch or cw
  local crossSize = vertical and cw or ch

  -- free space in the main direction and how it is shared
  local used, totalGrow = 0, 0
  for i, child in ipairs(el.children) do
    used = used + (vertical and child.needH or child.needW)
    if i > 1 then used = used + el.gap end
    totalGrow = totalGrow + (child.grow or 0)
  end
  local free = math.max(0, mainSize - used)
  local given, lastGrower = 0, nil
  local extra = {}
  for i, child in ipairs(el.children) do
    if (child.grow or 0) > 0 then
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
  for i, child in ipairs(el.children) do
    -- main direction: what it needs plus its share, cut at the end
    local m = (vertical and child.needH or child.needW) + (extra[i] or 0)
    m = math.max(0, math.min(m, mainEnd - pos))
    -- cross direction: align
    local need = vertical and child.needW or child.needH
    local c = math.min(need, crossSize)
    local offset = 0
    if el.align == "stretch" then
      c = crossSize
    elseif el.align == "center" then
      offset = math.floor((crossSize - c) / 2)
    elseif el.align == "end" then
      offset = crossSize - c
    end
    if vertical then
      place(child, cx + offset, pos, c, m)
    else
      place(child, pos, cy + offset, m, c)
    end
    pos = pos + m + el.gap
  end
end

---------------------------------------------------------------- draw
-- Every element draws itself into its rectangle, nothing outside it.

local function drawText(gpu, el, text)
  if el.w <= 0 or el.h <= 0 then return end
  gpu.set(el.x, el.y, unicode.sub(text, 1, el.w))
end

local function drawBorder(gpu, el)
  local s = BORDERS[el.border]
  local w, h = el.w, el.h
  if w < 2 or h < 2 then return end
  gpu.setForeground(FG)
  gpu.setBackground(BG)
  gpu.set(el.x, el.y, s[1] .. string.rep(s[5], w - 2) .. s[2])
  gpu.set(el.x, el.y + h - 1, s[3] .. string.rep(s[7] or s[5], w - 2) .. s[4])
  if h > 2 then
    local side = string.rep(s[6], h - 2)
    gpu.set(el.x, el.y + 1, side, true)                  -- true: vertical
    gpu.set(el.x + w - 1, el.y + 1, side, true)
  end
  if el.title and w > 4 then
    gpu.set(el.x + 1, el.y, unicode.sub(" " .. el.title .. " ", 1, w - 2))
  end
end

local function draw(gpu, el)
  if el.kind == "text" then
    gpu.setForeground(FG)
    gpu.setBackground(BG)
    drawText(gpu, el, el.text)
  elseif el.kind == "button" then
    if el.w <= 0 or el.h <= 0 then return end
    gpu.setForeground(BUTTON_FG)
    gpu.setBackground(el.color)
    gpu.fill(el.x, el.y, el.w, el.h, " ")
    local label = unicode.sub(el.label, 1, el.w)
    local lx = el.x + math.floor((el.w - unicode.len(label)) / 2)
    local ly = el.y + math.floor((el.h - 1) / 2)
    gpu.set(lx, ly, label)
  elseif el.children then                                -- spacers draw nothing
    if el.border then drawBorder(gpu, el) end
    for _, child in ipairs(el.children) do
      draw(gpu, child)
    end
  end
end

---------------------------------------------------------------- click
-- Every element knows its rectangle after place(), so finding the
-- button under the mouse is just: whose rectangle contains (x, y)?

local function findButton(el, x, y)
  if el.kind == "button" then
    if x >= el.x and x < el.x + el.w and y >= el.y and y < el.y + el.h then
      return el
    end
  elseif el.children then
    for _, child in ipairs(el.children) do
      local hit = findButton(child, x, y)
      if hit then return hit end
    end
  end
end

---------------------------------------------------------------- compare
-- Walk the old and the new description side by side. The same place in
-- the tree means "the same element". An element is drawn again if what
-- it draws itself, or its rectangle, changed.
--
-- A container with a border draws something itself. If its own part
-- changed, it is cleared and drawn again together with all its children,
-- because clearing its rectangle also wipes its children.

local function sameRect(a, b)
  return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function sameOwn(a, b)
  if a.kind ~= b.kind or not sameRect(a, b) then return false end
  if a.children then return a.border == b.border and a.title == b.title end
  return (a.text or a.label) == (b.text or b.label) and a.color == b.color
end

local function countDrawing(el)
  if el.kind == "spacer" then return 0 end
  if not el.children then return 1 end
  local n = el.border and 1 or 0
  for _, child in ipairs(el.children) do n = n + countDrawing(child) end
  return n
end

local function compare(old, new, toClear, toDraw)
  local function redraw()
    if old then toClear[#toClear + 1] = old end
    toDraw[#toDraw + 1] = new
  end

  -- new element, or a different kind of element at this place
  if not old or old.kind ~= new.kind then return redraw() end

  -- text or button: redraw if its text or rectangle changed
  if not new.children then
    if not sameOwn(old, new) then redraw() end
    return
  end

  -- container with a border whose own part changed: redraw it whole
  if (old.border or new.border) and not sameOwn(old, new) then
    return redraw()
  end

  -- otherwise the container itself stays: look at the children
  for i, child in ipairs(new.children) do
    compare(old.children[i], child, toClear, toDraw)
  end
  for i = #new.children + 1, #old.children do            -- removed children
    toClear[#toClear + 1] = old.children[i]
  end
end

local function clear(gpu, el)
  if el.w > 0 and el.h > 0 then
    gpu.setBackground(BG)
    gpu.fill(el.x, el.y, el.w, el.h, " ")
  end
end

-- First clear all old places, then draw all new ones, so clearing never
-- wipes out something that was just drawn. Returns how many drawing
-- elements were redrawn and how many there are.

local function drawChanges(gpu, old, new)
  local toClear, toDraw = {}, {}
  compare(old, new, toClear, toDraw)
  for _, el in ipairs(toClear) do clear(gpu, el) end
  local redrawn = 0
  for _, el in ipairs(toDraw) do
    draw(gpu, el)
    redrawn = redrawn + countDrawing(el)
  end
  return redrawn, countDrawing(new)
end

---------------------------------------------------------------- run
-- Ask the app for its description, then measure and place it. The
-- outermost element is always a screen that fills the whole area; if the
-- app gives something else, it is wrapped in a default screen.

local function build(view, w, h)
  local root = view()
  if root.kind ~= "screen" then root = ui.screen { root } end
  measure(root, true)
  place(root, 1, 1, w, h)
  return root
end

-- First frame: clear the screen and draw everything.

local function drawAll(gpu, root, w, h)
  gpu.setBackground(BG)
  gpu.fill(1, 1, w, h, " ")
  draw(gpu, root)
end

-- Development aid: with ui.debug = true, the bottom right corner shows
-- how many elements the last click redrew.

ui.debug = false

local function showDebug(gpu, w, h, redrawn, total)
  local text = string.format(" redrawn %d of %d ", redrawn, total)
  gpu.setForeground(0x000000)
  gpu.setBackground(0xFFCC00)
  gpu.set(math.max(1, w - #text + 1), h, text)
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
        local hit = findButton(root, math.floor(x), math.floor(y))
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
