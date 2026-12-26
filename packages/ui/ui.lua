-- pk.ui: build GUIs from a description instead of drawing commands.
--
-- Prototype step 3: describe -> measure -> place -> draw, then react to
-- clicks on buttons and redraw only what changed. Draws on the screen
-- like any OpenOS program (D21).

local component = require("component")
local event = require("event")
local term = require("term")
local unicode = require("unicode")

local ui = {}

local GAP = 1                 -- space between children of a row
local FG, BG = 0xFFFFFF, 0x000000
local BUTTON_FG, BUTTON_BG = 0xFFFFFF, 0x33AA55

---------------------------------------------------------------- building blocks
-- These only build tables. Nothing is measured or drawn here.

function ui.column(children)
  return {kind = "column", children = children}
end

function ui.row(children)
  return {kind = "row", children = children}
end

function ui.text(text)
  return {kind = "text", text = tostring(text)}
end

function ui.button(label, onClick)
  return {kind = "button", label = tostring(label), onClick = onClick}
end

---------------------------------------------------------------- pass 1: measure
-- From the inside out: every element works out how much space it needs
-- (el.needW x el.needH). Containers ask their children first.

local function measure(el)
  if el.kind == "text" then
    el.needW, el.needH = unicode.len(el.text), 1
  elseif el.kind == "button" then
    el.needW, el.needH = unicode.len(el.label) + 4, 1   -- "[ " .. label .. " ]"
  elseif el.kind == "column" then
    el.needW, el.needH = 0, 0
    for _, child in ipairs(el.children) do
      measure(child)
      el.needW = math.max(el.needW, child.needW)          -- widest child
      el.needH = el.needH + child.needH                   -- heights add up
    end
  elseif el.kind == "row" then
    el.needW, el.needH = 0, 0
    for i, child in ipairs(el.children) do
      measure(child)
      el.needW = el.needW + child.needW + (i > 1 and GAP or 0)  -- widths add up
      el.needH = math.max(el.needH, child.needH)                -- tallest child
    end
  end
end

---------------------------------------------------------------- pass 2: place
-- From the outside in: every container gives each child its rectangle
-- (el.x, el.y, el.w, el.h). If there is not enough space, the rectangle
-- is smaller than needed and drawing cuts the rest off.

local function place(el, x, y, w, h)
  el.x, el.y = x, y
  el.w = math.max(0, math.min(el.needW, w))
  el.h = math.max(0, math.min(el.needH, h))
  if el.kind == "column" then
    local cy = y
    for _, child in ipairs(el.children) do
      place(child, x, cy, w, y + h - cy)                  -- below the previous one
      cy = cy + child.needH
    end
  elseif el.kind == "row" then
    local cx = x
    for _, child in ipairs(el.children) do
      place(child, cx, y, x + w - cx, el.needH)           -- right of the previous one
      cx = cx + child.needW + GAP
    end
  end
end

---------------------------------------------------------------- draw
-- Every element draws itself into its rectangle, nothing outside it.

local function drawText(gpu, el, text)
  if el.w <= 0 or el.h <= 0 then return end
  gpu.set(el.x, el.y, unicode.sub(text, 1, el.w))
end

local function draw(gpu, el)
  if el.kind == "text" then
    gpu.setForeground(FG)
    gpu.setBackground(BG)
    drawText(gpu, el, el.text)
  elseif el.kind == "button" then
    gpu.setForeground(BUTTON_FG)
    gpu.setBackground(BUTTON_BG)
    drawText(gpu, el, "[ " .. el.label .. " ]")
  else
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
-- Only text and buttons draw something; containers just arrange.
-- This collects them, keyed by their place in the tree ("1.2.1" =
-- first child, its second child, its first child), so the same key in
-- the old and the new description means "the same element".

local function leaves(el, key, out)
  out = out or {}
  if el.children then
    for i, child in ipairs(el.children) do
      leaves(child, key .. "." .. i, out)
    end
  else
    out[key] = el
  end
  return out
end

local function content(el)
  return el.kind .. ":" .. (el.text or el.label or "")
end

local function same(a, b)
  return content(a) == content(b)
    and a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function clear(gpu, el)
  if el.w > 0 and el.h > 0 then
    gpu.setBackground(BG)
    gpu.fill(el.x, el.y, el.w, el.h, " ")
  end
end

---------------------------------------------------------------- run
-- Ask the app for its description, then measure and place it.

local function build(view, w, h)
  local root = view()
  measure(root)
  place(root, 1, 1, w, h)
  return root
end

-- First frame: clear the screen and draw everything.

local function drawAll(gpu, root, w, h)
  gpu.setBackground(BG)
  gpu.fill(1, 1, w, h, " ")
  draw(gpu, root)
end

-- Later frames: compare with the previous description and draw only
-- what changed. First clear all old places, then draw all new ones, so
-- clearing never wipes out something that was just drawn.
-- Returns how many elements were redrawn and how many there are.

local function drawChanges(gpu, old, new)
  local before, after = leaves(old, "1"), leaves(new, "1")
  local changed, total = {}, 0
  for key, el in pairs(after) do
    total = total + 1
    if not before[key] or not same(before[key], el) then
      changed[#changed + 1] = el
    end
  end
  for key, el in pairs(before) do
    if not after[key] or not same(el, after[key]) then
      clear(gpu, el)
    end
  end
  for _, el in ipairs(changed) do
    draw(gpu, el)
  end
  return #changed, total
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
