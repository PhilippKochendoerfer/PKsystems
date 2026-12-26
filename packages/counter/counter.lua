-- counter: a click counter, the first test app for pk.ui.
-- Prototype step 5: a header across the whole width, the counter in the
-- middle, the border samples at the bottom. Click +1 ... +1000 or Reset.
-- Press any key to quit.

local ui = require("pk.ui")
ui.debug = true   -- development only: show how much each click redraws

local clicks = 0

local function sample(style)
  return ui.column { border = style, padding = {0, 1},
    ui.text(style),
  }
end

local function view()
  return ui.screen { title = "Counter", padding = {1, 2}, align = "stretch",
    -- header: the spacer pushes the hint to the right end
    ui.row {
      ui.text("PKsystems Counter"),
      ui.spacer(),
      ui.text("any key: quit"),
    },
    ui.spacer(),                                   -- pushes the rest down
    -- spacers on both sides put the counter in the middle
    ui.row { gap = 0,
      ui.spacer(),
      ui.column { border = "round", title = "Counter", padding = {0, 1},
                  gap = 1, align = "stretch",
        ui.text("Clicks: " .. clicks),
        -- stretch makes all buttons as wide as the widest
        ui.button("+1", function() clicks = clicks + 1 end, {padding = {0, 4}}),
        ui.button("+10", function() clicks = clicks + 10 end, {padding = {0, 4}}),
        ui.button("+100", function() clicks = clicks + 100 end, {padding = {0, 4}}),
        ui.button("+1000", function() clicks = clicks + 1000 end, {padding = {0, 4}}),
        ui.button("Reset", function() clicks = 0 end,
                  {padding = {0, 4}, color = 0xCC3333}),
      },
      ui.spacer(),
    },
    ui.spacer(),                                   -- and the samples to the bottom
    ui.row {
      ui.spacer(),
      sample("single"), sample("double"), sample("thick"), sample("round"),
      sample("block"),
      ui.spacer(),
    },
  }
end

ui.run(view)
