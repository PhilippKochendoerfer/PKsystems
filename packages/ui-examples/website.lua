-- ui-website: an example for pk.ui. A typical small website or app:
-- header with navigation, hero, feature cards, big numbers, a product
-- list with a cart, an about page and a footer.
-- All colours come from the theme.
--   ui-website          dark (the default theme)
--   ui-website light    light colours
-- Click around; any key quits.

local ui = require("pk.ui")
local Theme = require("pk.ui.theme")

local theme                                -- "light": the light colours
if ({...})[1] == "light" then
  theme = Theme.readFile("/usr/share/pk/themes/light.cfg")
end

local page = "Home"
local cart = 0

local PRODUCTS = {
  {"Desktop", "Windows, a task bar and a start menu.", "free"},
  {"Mobile", "A phone screen for tablets and small monitors.", "free"},
  {"Terminal", "A text shell with tabs and history.", "free"},
  {"Themes", "Dark, light and a classic look.", "5 coins"},
}

---------------------------------------------------------------- parts
local function nav(name)
  return ui.button(name, function() page = name end,
                   {size = "compact", variant = page == name and "primary" or "default"})
end

local function header()
  return ui.row { bg = "surface", padding = {1, 2}, gap = 2, align = "center",
    ui.text("PKsystems", {variant = "title"}),
    ui.spacer(),
    nav("Home"), nav("Products"), nav("About"),
    ui.text("  Cart (" .. cart .. ")", {variant = "muted"}),
    ui.button("Sign in", function() end, {size = "compact", variant = "primary"}),
  }
end

local function footer()
  return ui.row { bg = "surface", padding = {0, 2},
    ui.text("© 2026 PKsystems  ·  Imprint  ·  Privacy", {variant = "muted"}),
    ui.spacer(),
    ui.text("Any key quits.", {variant = "muted"}),
  }
end

local function feature(title, line1, line2)
  return ui.column { variant = "card", gap = 1, grow = 1,
    ui.text(title, {variant = "title"}),
    ui.column {
      ui.text(line1, {variant = "muted"}),
      ui.text(line2, {variant = "muted"}),
    },
    ui.button("Learn more", function() page = "About" end, {size = "compact"}),
  }
end

local function stat(number, label)
  return ui.column { variant = "card", grow = 1, align = "center",
    ui.text(number, {size = "huge", fg = "primary"}),
    ui.text(label, {variant = "muted"}),
  }
end

---------------------------------------------------------------- pages
local function home()
  return ui.column { gap = 2, align = "stretch",
    ui.column { gap = 1,
      ui.text("Graphical surfaces for OC", {size = "large"}),
      ui.text("Desktop, mobile and terminal for OpenComputers, built on OpenOS.",
              {variant = "muted"}),
      ui.row { gap = 2,
        ui.button("Get started", function() page = "Products" end, {variant = "primary"}),
        ui.button("Learn more", function() page = "About" end),
      },
    },
    ui.row { gap = 3,
      feature("Fast", "Redraws only what changed,", "not the whole screen."),
      feature("Themes", "Dark, light, your own:", "one file changes every app."),
      feature("Simple", "Describe the screen,", "pk.ui does the drawing."),
    },
    ui.row { gap = 3,
      stat("12", "apps"),
      stat("3", "surfaces"),
      stat("0", "OpenOS files changed"),
    },
  }
end

local function products()
  local list = { gap = 1, align = "stretch",
    ui.text("Products", {variant = "title"}),
  }
  for _, p in ipairs(PRODUCTS) do
    list[#list + 1] = ui.row { variant = "card", gap = 3, align = "center",
      ui.column {
        ui.text(p[1]),
        ui.text(p[2], {variant = "muted"}),
      },
      ui.spacer(),
      ui.text(p[3]),
      ui.button("Add to cart", function() cart = cart + 1 end, {variant = "primary"}),
    }
  end
  return ui.column(list)
end

local function about()
  return ui.column { variant = "card", gap = 1,
    ui.text("About", {variant = "title"}),
    ui.column {
      ui.text("PKsystems is a fictional company that builds graphical surfaces"),
      ui.text("and apps for OpenComputers. This page is a demo of pk.ui:"),
      ui.text("everything you see is described in one Lua table per click."),
    },
    ui.button("Back home", function() page = "Home" end),
  }
end

local PAGES = {Home = home, Products = products, About = about}

---------------------------------------------------------------- view
local function view()
  return ui.screen { align = "stretch",
    header(),
    ui.column { padding = {1, 4}, grow = 1, align = "stretch",
      PAGES[page](),
    },
    footer(),
  }
end

ui.run(view, {debug = true, theme = theme})
