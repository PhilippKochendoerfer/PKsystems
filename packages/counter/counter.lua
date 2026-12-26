-- counter: a click counter, the first test app for pk.ui.
-- Prototype step 6d: a header across the whole width, the counter in the
-- middle, the border samples at the bottom, all on a blue background.
-- Its own theme makes all buttons round (pills); Colour and Fill say
-- radius = false on the element, which wins over the theme.
-- Click +1 ... +1000 or Reset; Colour switches the counter's look, Fill
-- lets it share all free space with a log of the last clicks.
-- Press any key to quit.

local ui = require("pk.ui")

local clicks = 0

-- The counter box cycles through these looks. A box with a line border
-- stays transparent (no background); a filled box has no line border:
-- either none at all, or a half block border that lies flush against
-- the area.
local COLOURS = {
  {border = "round"},                                     -- transparent
  {bg = 0xDDDDDD, fg = 0x000000, radius = "medium"},      -- round panel
  {bg = 0x000080, fg = 0xFFFF00, border = "full", radius = "small"},
  {bg = 0x330000, fg = 0xFF8888, border = "half", radius = "small"},
}
local colour = 1

-- false: the counter sits in the middle; true: it fills all free space,
-- shared with a log box
local fill = false

-- The last clicks, newest first, shown in the log box.
local LOG_SIZE = 8
local log = {}

-- Wrap a button function so that every click is also logged.
local function logged(name, fn)
  return function()
    fn()
    table.insert(log, 1, name .. "  -> " .. clicks)
    log[LOG_SIZE + 1] = nil
  end
end

local function sample(style, radius)
  return ui.column { border = style, radius = radius, padding = {0, 1},
    ui.text(radius and style .. " r" or style),
  }
end

local function counterBox()
  local c = COLOURS[colour]
  local box = {
    gap = 1, align = "stretch", bg = c.bg, fg = c.fg, radius = c.radius,
    border = c.border, title = c.border and "Counter",
    padding = c.border and {0, 1} or {1, 2},
    grow = fill and 1 or 0,              -- in the row: take the free width
  }
  local function add(el) box[#box + 1] = el end
  if c.border then
    add(ui.text("Clicks: " .. clicks))
  else
    -- no border to hold the title: title and count as one block, no gap
    add(ui.column { ui.text("Counter"), ui.text("Clicks: " .. clicks) })
  end
  -- stretch makes all buttons as wide as the widest
  add(ui.button("+1", logged("+1", function() clicks = clicks + 1 end), {padding = {0, 4}}))
  add(ui.button("+10", logged("+10", function() clicks = clicks + 10 end), {padding = {0, 4}}))
  add(ui.button("+100", logged("+100", function() clicks = clicks + 100 end), {padding = {0, 4}}))
  add(ui.button("+1000", logged("+1000", function() clicks = clicks + 1000 end), {padding = {0, 4}}))
  add(ui.button("Reset", logged("Reset", function() clicks = 0 end),
                {padding = {0, 4}, variant = "danger"}))
  add(ui.button("Colour", function() colour = colour % #COLOURS + 1 end,
                {padding = {0, 4}, variant = "neutral", radius = false}))
  add(ui.button(fill and "Center" or "Fill", function() fill = not fill end,
                {padding = {0, 4}, variant = "neutral", radius = false}))
  return ui.column(box)
end

-- Transparent box with the last clicks. In fill mode it shares the free
-- width with the counter: grow 2 against the counter's 1, so it gets two
-- thirds of what is left after both got what they need.
local function logBox()
  local box = { border = "round", title = "Log", padding = {0, 1},
                grow = 2 }
  if #log == 0 then box[1] = ui.text("(no clicks yet)") end
  for i, line in ipairs(log) do box[i] = ui.text(line) end
  return ui.column(box)
end

local function middle()
  if fill then
    -- the row takes the free height (grow), both boxes its whole height
    -- (stretch) and share the free width (grow on the boxes)
    return ui.row { gap = 2, grow = 1, align = "stretch",
      counterBox(),
      logBox(),
    }
  end
  -- spacers on all sides put the counter in the middle
  return ui.column { grow = 1, align = "stretch",
    ui.spacer(),
    ui.row { gap = 0, ui.spacer(), counterBox(), ui.spacer() },
    ui.spacer(),
  }
end

local function view()
  return ui.screen { title = "Counter", padding = {1, 2}, align = "stretch",
                     gap = 1, bg = 0x224466,
    -- header: the spacer pushes the hint to the right end
    ui.row {
      ui.text("PKsystems Counter"),
      ui.spacer(),
      ui.text("any key: quit"),
    },
    middle(),                                      -- takes all free height
    ui.row {
      ui.spacer(),
      sample("single"), sample("double"), sample("thick"), sample("round"),
      sample("full"), sample("half"), sample("full", "small"),
      sample("half", "small"),
      ui.spacer(),
    },
  }
end

ui.run(view, {
  debug = true,                         -- show how much each click redraws
  -- the app's own theme: one row pills
  theme = { button = { size = "compact", radius = "full" } },
})
