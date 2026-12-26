-- ui-defaults: an example for pk.ui with nothing but its defaults:
-- buttons in every variant, cards and muted text.
-- All colours come from the theme.
--   ui-defaults         dark (the default theme)
--   ui-defaults light   light colours
-- Click the buttons; any key quits.

local ui = require("pk.ui")
local Theme = require("pk.ui.theme")

local theme                                -- "light": the light colours
if ({...})[1] == "light" then
  theme = Theme.readFile("/usr/share/pk/themes/light.cfg")
end

local last, clicks = "nothing yet", 0
local function press(name)
  return function() last, clicks = name, clicks + 1 end
end

local function view()
  return ui.screen { padding = {1, 2}, gap = 1,
    ui.text("pk.ui defaults"),
    ui.text("Nothing in this program sets a colour.", {variant = "muted"}),

    ui.column { variant = "card", gap = 1,
      ui.text("Buttons"),
      ui.row {
        ui.button("Cancel", press("Cancel")),
        ui.button("Save", press("Save"), {variant = "primary"}),
        ui.button("Delete", press("Delete"), {variant = "danger"}),
        ui.button("More", press("More"), {variant = "neutral"}),
      },
      ui.text("Options on single buttons:", {variant = "muted"}),
      ui.row {
        ui.button("Large", press("Large"), {size = "large"}),
        ui.button("Compact", press("Compact"), {size = "compact"}),
        ui.button("Pill", press("Pill"), {size = "compact", radius = "full"}),
        ui.button("Square", press("Square"), {radius = false}),
      },
    },

    ui.row { gap = 2,
      ui.column { variant = "card",
        ui.text("A card"),
        ui.text("variant = \"card\"", {variant = "muted"}),
      },
      ui.column { variant = "card",
        ui.text("Last click: " .. last),
        ui.text(clicks .. " clicks", {variant = "muted"}),
      },
    },

    ui.text("Any key quits.  ui-defaults light: the light colours.",
            {variant = "muted"}),
  }
end

ui.run(view, {debug = true, theme = theme})
