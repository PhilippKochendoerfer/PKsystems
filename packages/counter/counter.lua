-- counter: a click counter, the first test app for pk.ui.
-- Prototype step 4: the counter in a round border, and below it one box
-- per border style. Click +1 or Reset. Press any key to quit.

local ui = require("pk.ui")
ui.debug = true   -- development only: show how much each click redraws

local clicks = 0

local function sample(style)
  return ui.column { border = style, padding = {0, 1},
    ui.text(style),
  }
end

local function view()
  return ui.column { padding = {1, 2}, gap = 1,
    ui.column { border = "round", title = "Counter", padding = {0, 1}, gap = 1,
      ui.text("Clicks: " .. clicks),
      ui.row { gap = 2,
        ui.button("+1", function() clicks = clicks + 1 end, {padding = {1, 3}}),
        ui.button("Reset", function() clicks = 0 end,
                  {padding = {1, 2}, color = 0xCC3333}),
      },
    },
    ui.row { gap = 1,
      sample("single"), sample("double"), sample("thick"), sample("round"),
      sample("block"),
    },
  }
end

ui.run(view)
