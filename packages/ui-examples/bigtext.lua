-- ui-bigtext: an example for pk.ui. The text sizes md, lg
-- (variant title), xl and xxl, and every character of the font.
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
    sample("md", ui.text("Settings: Typography, jumpy quiz. 12:45 ÄÖÜ äöü ß")),
    sample("lg  (variant title)",
           ui.text("Settings: Typography, jumpy quiz. 12:45 ÄÖÜ äöü ß", {variant = "title"})),
    sample("xl", ui.text("Cogs 12:45 ÄÖÜ", {size = "xl"})),
    sample("xxl", ui.text("Gaq 42", {size = "xxl"})),
    ui.row { gap = 4,
      ui.column { variant = "card", gap = 1,
        ui.text("Counter", {variant = "title"}),
        ui.text("42", {size = "xl", fg = "primary"}),
        ui.text("A card with a title and a big number."),
      },
      ui.text("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~°", {size = "lg"}),
    },
  }
end

ui.run(view, {theme = theme})
