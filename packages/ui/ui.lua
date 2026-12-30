-- pk.ui: build GUIs from a description instead of drawing commands.
--
-- Prototype step 6g: describe -> measure -> place -> draw, react to clicks
-- on buttons and redraw only what changed. Draws on the screen like any
-- OpenOS program (D21).
--
-- This file is what apps load with require("pk.ui"). The rest:
--   element.lua     the base of every element      (pk.ui.element)
--   theme.lua       how elements look (D22)        (pk.ui.theme)
--   shape.lua       filled areas with round corners (pk.ui.shape)
--   font.lua        big text from a pixel font     (pk.ui.font)
--   font16.lua      hand drawn glyphs for xl, xxl (pk.ui.font16)
--   layout/*.lua    elements that arrange others   (pk.ui.layout.<name>)
--   elements/*.lua  elements that show something   (pk.ui.elements.<name>)

local component = require("component")
local computer = require("computer")
local event = require("event")
local term = require("term")
local E = require("pk.ui.element")
local Theme = require("pk.ui.theme")

local ui = {}

ui.spacer = require("pk.ui.layout.spacer").new
ui.text   = require("pk.ui.elements.text").new
ui.button = require("pk.ui.elements.button").new
ui.column = require("pk.ui.layout.column").new
ui.row    = require("pk.ui.layout.row").new
ui.screen = require("pk.ui.layout.screen").new

-- True if the screen is at breakpoint name or bigger (D29), e.g.
-- ui.from("md"); for values of the app's own, such as the length of a
-- bar. Only inside the view, while ui.run runs.
function ui.from(name)
  return E.from(name, 2)
end

---------------------------------------------------------------- redraw
-- First clear all old places, then draw all new ones, so clearing never
-- wipes out something that was just drawn. Returns how many drawing
-- elements were redrawn and how many there are.

local function drawChanges(gpu, old, new)
  local toClear, toDraw = {}, {}
  E.compare(old, new, toClear, toDraw)
  for _, el in ipairs(toClear) do E.clear(gpu, el) end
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
-- app gives something else, it is wrapped in a default screen. The
-- screen starts with the default colours; everything inherits from there.

local function build(view, w, h, theme)
  local root = view()
  if root.kind ~= "screen" then root = ui.screen { root } end
  root:measure(theme, true)
  root:place(1, 1, w, h, E.FG, E.BG)
  return root
end

-- First frame: clear the screen and draw everything.

local function drawAll(gpu, root, w, h)
  gpu.setBackground(root.bgUsed)
  gpu.fill(1, 1, w, h, " ")
  root:draw(gpu)
end

-- Development aid: the bottom right corner shows how many elements the
-- last click redrew.

local function showDebug(gpu, w, h, redrawn, total)
  local s = string.format(" redrawn %d of %d ", redrawn, total)
  gpu.setForeground(0x000000)
  gpu.setBackground(0xFFCC00)
  gpu.set(math.max(1, w - #s + 1), h, s)
end

---------------------------------------------------------------- too small
-- The smallest tier whose GPU and screen hold w x h characters, or nil
-- (Settings.scala of OpenComputers master-MC1.12).
local TIERS = { {50, 16}, {80, 25}, {160, 50} }
local function tierFor(w, h)
  for tier, size in ipairs(TIERS) do
    if w <= size[1] and h <= size[2] then return tier end
  end
end

-- Words of text in lines of at most width characters.
local function wrap(text, width)
  local lines, line = {}, ""
  for word in text:gmatch("%S+") do
    if line == "" then
      line = word
    elseif #line + 1 + #word <= width then
      line = line .. " " .. word
    else
      lines[#lines + 1] = line
      line = word
    end
  end
  if line ~= "" then lines[#lines + 1] = line end
  return lines
end

-- Instead of a view cut off at the edge, where buttons may be missing:
-- say how much space it needs and what would help, until a key.
local function tooSmall(gpu, w, h, needW, needH, theme)
  local maxW, maxH = gpu.maxResolution()
  local text = {
    "The screen is too small for this program.",
    string.format("It needs %d x %d characters, the screen %d x %d.",
      needW, needH, w, h),
  }
  if needW <= maxW and needH <= maxH then
    text[#text + 1] = string.format("This screen can show more: resolution %d %d", maxW, maxH)
  else
    local tier = tierFor(needW, needH)
    if tier then
      text[#text + 1] = string.format("A screen and GPU of tier %d are enough.", tier)
    end
  end
  text[#text + 1] = "Any key quits."
  gpu.setForeground(Theme.color(theme, "text"))
  gpu.setBackground(Theme.color(theme, "page"))
  gpu.fill(1, 1, w, h, " ")
  local y = 1
  for _, paragraph in ipairs(text) do
    for _, line in ipairs(wrap(paragraph, w)) do
      gpu.set(1, y, line)
      y = y + 1
    end
    y = y + 1
  end
  repeat until event.pull() == "key_down"
end

---------------------------------------------------------------- run

-- Draw, then wait for events: a click on a button calls its function and
-- redraws what changed; any key quits. If the view does not fit into the
-- resolution at start, a short text says what it needs instead.
--   options.theme  the app's own theme (layer 2 in D22); only the
--                  values it names change
--   options.every  seconds: also call view() this often and redraw what
--                  changed, for values that change on their own
--   options.fit    true: while the app runs, the screen gets the smallest
--                  resolution its content fits in, with the same aspect
--                  ratio as before, so everything gets as big as the
--                  screen allows and no new black edges appear. If the
--                  content grows later, the resolution grows too (never
--                  shrinks again). The old one comes back at the end.
--   options.debug  true: show how much each click redraws (development)
-- Options belong to this run only: the library itself stays loaded and is
-- shared by all programs until reboot.

function ui.run(view, options)
  options = options or {}
  local gpu = component.gpu
  local oldW, oldH = gpu.getResolution()
  local oldFG, oldBG = gpu.getForeground(), gpu.getBackground()
  local w, h = oldW, oldH
  local resized = false
  local every = tonumber(options.every)
  if every and every <= 0 then every = nil end

  -- fit: the smallest resolution with the old aspect ratio that holds
  -- needW x needH; true if it changed.
  local function fit(needW, needH)
    local f = math.min(1, math.max(needW / oldW, needH / oldH))
    local rw = math.max(w, math.ceil(oldW * f))   -- never shrink again
    local rh = math.max(h, math.ceil(oldH * f))
    if rw == w and rh == h then return false end
    if not gpu.setResolution(rw, rh) then return false end
    resized = true
    w, h = gpu.getResolution()
    return true
  end

  local ok, err = pcall(function()
    local theme = Theme.load(options.theme, gpu.getDepth()) -- read once, at start
    E.setSize(w, h, theme.breakpoints)          -- the breakpoint, until the end
    local probe = build(view, w, h, theme)
    if probe.needW > w or probe.needH > h then  -- fit never grows either
      tooSmall(gpu, w, h, probe.needW, probe.needH, theme)
      return
    end
    if options.fit then
      w, h = 1, 1                               -- start from nothing
      if not fit(probe.needW, probe.needH) then w, h = oldW, oldH end
    end
    local root = build(view, w, h, theme)
    drawAll(gpu, root, w, h)
    local function redraw()
      local new = build(view, w, h, theme)
      if options.fit and (new.needW > w or new.needH > h)
          and fit(new.needW, new.needH) then
        root = build(view, w, h, theme)          -- a new size: all again
        drawAll(gpu, root, w, h)
        return
      end
      local redrawn, total = drawChanges(gpu, root, new)
      root = new
      if options.debug then showDebug(gpu, w, h, redrawn, total) end
    end
    local due = every and computer.uptime() + every
    while true do
      -- With every, wait at most until the next redraw is due, so clicks
      -- do not hold it back.
      local name, _, x, y
      if due then
        name, _, x, y = event.pull(math.max(0, due - computer.uptime()))
      else
        name, _, x, y = event.pull()
      end
      if name == "touch" then
        -- precise mode (tier 3) can deliver fractions: round down
        local hit = root:find(math.floor(x), math.floor(y))
        if hit and hit.onClick then
          hit.onClick()
          redraw()
        end
      elseif name == "key_down" then
        break
      end
      if due and computer.uptime() >= due then
        redraw()
        due = computer.uptime() + every
      end
    end
  end)

  E.setSize(nil, nil)
  gpu.setForeground(oldFG)
  gpu.setBackground(oldBG)
  if resized then gpu.setResolution(oldW, oldH) end
  term.clear()
  if not ok then error(err, 0) end
end

return ui
