-- ui-buttons: an example for pk.ui. The button sizes (compact, normal,
-- large) with and without edge, each next to a card, so buttons and
-- cards can be told apart.
-- All colours come from the theme.
--   ui-buttons          dark (the default theme)
--   ui-buttons light    light colours
-- Click the buttons; any key quits.

local ui = require("pk.ui")
local Theme = require("pk.ui.theme")

local theme                                -- "light": the light colours
if ({...})[1] == "light" then
  theme = Theme.readFile("/usr/share/pk/themes/light.cfg")
end

local last = "nothing yet"
local function press(name) return function() last = name end end

local LOOKS = {
  {"compact",        "compact", false},
  {"normal",         "normal",  false},
  {"normal + edge",  "normal",  true},
  {"large",          "large",   false},
  {"large + edge",   "large",   true},
}

local function view()
  local rows = {
    padding = {1, 2}, gap = 1,
    ui.text("size = ..., edge = ...   Last click: " .. last),
  }
  for _, l in ipairs(LOOKS) do
    local name, size, edge = l[1], l[2], l[3]
    local function b(label, opts)
      opts.size, opts.edge = size, edge
      return ui.button(label, press(name .. ": " .. label), opts)
    end
    rows[#rows + 1] = ui.row { gap = 2, align = "center",
      ui.text(string.format("%-16s", name), {variant = "muted"}),
      b("Cancel", {}),
      b("Save", {variant = "primary"}),
      b("Delete", {variant = "danger"}),
      b("Square", {radius = false}),
      b("Pill", {radius = "full"}),
      ui.column { variant = "card",
                  padding = size == "compact" and {0, 2} or {1, 2},
        ui.text("A card, not a button"),
      },
    }
  end
  rows[#rows + 1] = ui.text("Any key quits.  ui-buttons light: the light colours.",
                            {variant = "muted"})
  return ui.screen(rows)
end

ui.run(view, {debug = true, theme = theme})
