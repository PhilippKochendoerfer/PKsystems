-- pk.ui.element: the base of every element, and what all parts share.
--
-- Every kind of element is a prototype: a table with its own functions
-- (measure, place, draw, ...). Elements find these functions through
-- their metatable. Prototypes inherit from each other:
--
--   element                 defaults for everything        (this file)
--    ├─ text                                               (elements/)
--    ├─ button                                             (elements/)
--    ├─ spacer                                             (layout/)
--    └─ container           abstract: children, layout     (layout/)
--        ├─ column                                         (layout/)
--        │   └─ screen                                     (layout/)
--        └─ row                                            (layout/)

local Theme = require("pk.ui.theme")

local M = {}

-- Fallback colours behind the screen, if the theme gives none.
M.FG, M.BG = 0xFFFFFF, 0x000000

-- Clear an element's place with what is behind it.
function M.clear(gpu, el)
  if el.w > 0 and el.h > 0 then
    gpu.setBackground(el.behind or M.BG)
    gpu.fill(el.x, el.y, el.w, el.h, " ")
  end
end

---------------------------------------------------------------- prototypes
-- extend(parent) makes a new prototype that inherits from parent: what it
-- does not define itself is looked up in parent.

function M.extend(parent)
  local proto = setmetatable({}, {__index = parent})
  proto.__index = proto
  return proto
end

---------------------------------------------------------------- compare helpers

-- Remember that old must be cleared and new drawn.
function M.redraw(old, new, toClear, toDraw)
  if old then toClear[#toClear + 1] = old end
  toDraw[#toDraw + 1] = new
end

-- Walk the old and the new description side by side. The same place in
-- the tree means "the same element". A different kind of element there
-- is always redrawn; otherwise the new element decides.
function M.compare(old, new, toClear, toDraw)
  if not old or old.kind ~= new.kind then
    return M.redraw(old, new, toClear, toDraw)
  end
  new:compare(old, toClear, toDraw)
end

function M.sameRect(a, b)
  return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

---------------------------------------------------------------- breakpoints
-- Layouts by screen size (D29). The theme names breakpoints by width
-- and height in characters, e.g. breakpoints = { md = {80, 20} }; one is
-- reached when the screen is at least that wide and that tall. Below all
-- of them is "base". ui.run sets the size once, when the app starts.

local width, height, points = nil, nil, nil -- points: {name, w, h}, largest first

function M.setSize(w, h, breakpoints)
  width, height, points = w, h, {}
  for name, size in pairs(breakpoints or {}) do
    if type(size) ~= "table" or not size[1] or not size[2] then
      error("breakpoint " .. tostring(name) .. " needs {width, height}", 0)
    end
    points[#points + 1] = {name, size[1], size[2]}
  end
  table.sort(points, function(a, b) return a[2] * a[3] > b[2] * b[3] end)
end

local function reached(p)
  return width >= p[2] and height >= p[3]
end

-- Is the screen at breakpoint name or bigger? "base" always is.
function M.from(name, level)
  if not width then
    error("breakpoints are known only while ui.run runs", (level or 1) + 1)
  end
  if name == "base" then return true end
  for _, p in ipairs(points) do
    if p[1] == name then return reached(p) end
  end
  error("unknown breakpoint: " .. tostring(name), (level or 1) + 1)
end

-- A value per breakpoint is a table with names, not a list:
-- { base = "sm", md = "md" }. Gives the value for the width now: the
-- largest breakpoint reached that has one, else base. Other values stay
-- as they are; so does a list such as padding = {1, 2}.
function M.pick(v)
  if type(v) ~= "table" or v[1] ~= nil or not width then return v end
  for _, p in ipairs(points) do
    if reached(p) and v[p[1]] ~= nil then return v[p[1]] end
  end
  return v.base
end

-- visibleFrom = "md": only from md up; hiddenFrom = "md": only below md.
function M.visible(el)
  local o = el.opts or {}
  if o.visibleFrom and not M.from(o.visibleFrom, 2) then return false end
  if o.hiddenFrom and M.from(o.hiddenFrom, 2) then return false end
  return true
end

---------------------------------------------------------------- options

function M.paddingOf(p)
  if type(p) == "number" then return p, p end
  if type(p) == "table" then return p[1] or 0, p[2] or p[1] or 0 end
  return 0, 0
end

-- level: where error() points to, so the message names the app's line
function M.growOf(g, level)
  if g == nil then return 0 end
  if type(g) ~= "number" or g < 0 then
    error("grow must be a number >= 0, got " .. tostring(g), level)
  end
  return g
end

---------------------------------------------------------------- element
-- Defaults for every element. A new kind of element only defines what is
-- different.

local element = {kind = "element", grow = 0, opts = {}}
element.__index = element
M.element = element

-- Look up what the theme says for my kind (and my variant). Called at
-- the start of measure, so every value is known before any size is
-- worked out.
--   self.opts   what the app gave (layer 1)
--   self.style  what the theme says for me (layers 2 to 5)
function element:resolve(theme)
  local style = theme[self.kind] or {}
  if style.variants then
    local name = M.pick(self.opts.variant) or "default"
    local variant = style.variants[name]
    if not variant then
      error("unknown variant for " .. self.kind .. ": " .. tostring(name), 0)
    end
    style = Theme.merge(style, variant)
  end
  self.style = style
  self.fg = Theme.color(theme, self:get("fg"))
  self.bg = Theme.color(theme, self:get("bg"))
end

-- One value: the element's own option wins, otherwise the theme's. Both
-- may give a value per breakpoint (D29).
function element:get(name)
  local v = M.pick(self.opts[name])
  if v == nil then v = M.pick(self.style[name]) end
  return v
end

-- pass 1, from the inside out: how much space do I need?
function element:measure(theme)
  self:resolve(theme)
  self.needW, self.needH = 0, 0
end

-- pass 2, from the outside in: this is my rectangle, and these are the
-- colours of my parent. Colours are inherited: what I do not set myself
-- comes from my parent.
--   self.fgUsed, self.bgUsed  the colours I draw with
--   self.behind               my parent's background: what is behind me,
--                             used to clear my place
function element:place(x, y, w, h, fg, bg)
  self.x, self.y = x, y
  self.w, self.h = math.max(0, w), math.max(0, h)
  self.fgUsed = self.fg or fg
  self.bgUsed = self.bg or bg
  self.behind = bg
end

-- Do my colours, as inherited, match the old version?
function element:sameColors(old)
  return self.fgUsed == old.fgUsed and self.bgUsed == old.bgUsed
     and self.behind == old.behind
end

-- Draw myself into my rectangle, nothing outside it.
function element:draw(gpu)
end

-- Is what I draw myself the same as in the old version?
function element:sameOwn(old)
  return M.sameRect(self, old)
end

-- Compare with the old version at the same place: redraw if my own part
-- changed.
function element:compare(old, toClear, toDraw)
  if not self:sameOwn(old) then M.redraw(old, self, toClear, toDraw) end
end

-- The element under the mouse that reacts to clicks, or nil.
function element:find(x, y)
  return nil
end

-- How many elements draw something (for the debug display).
function element:countDrawing()
  return 1
end

return M
