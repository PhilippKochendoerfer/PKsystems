-- ui-bigtext: an example for pk.ui. The text sizes normal, large
-- (variant title), huge and giant, and every character of the font.
-- All colours come from the theme.
--   ui-bigtext          dark (the default theme)
--   ui-bigtext light    light colours
-- Any key quits.

local ui = require("pk.ui")
local Theme = require("pk.ui.theme")

local theme                                -- "light": the light colours
if ({...})[1] == "light" then
  theme = Theme.readFile("/usr/share/pk/themes/light.cfg")
end

local function sample(label, el)
  return ui.column { ui.text(label, {variant = "muted"}), el }
end

local function view()
  return ui.screen { padding = {1, 2}, gap = 1,
    sample("normal", ui.text("Settings: Typography, jumpy quiz. 12:45 ÄÖÜ äöü ß")),
    sample("large  (variant title)",
           ui.text("Settings: Typography, jumpy quiz. 12:45 ÄÖÜ äöü ß", {variant = "title"})),
    sample("huge", ui.text("Cogs 12:45 ÄÖÜ", {size = "huge"})),
    sample("giant", ui.text("Gaq 42", {size = "giant"})),
    ui.row { gap = 4,
      ui.column { variant = "card", gap = 1,
        ui.text("Counter", {variant = "title"}),
        ui.text("42", {size = "huge", fg = "primary"}),
        ui.text("A card with a title and a big number."),
      },
      ui.text("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~°", {size = "large"}),
    },
  }
end

ui.run(view, {theme = theme})
