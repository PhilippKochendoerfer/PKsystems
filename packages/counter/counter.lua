-- counter: a click counter, the first test app for pk.ui.
-- Prototype step 3: click +1 or Reset. Press any key to quit.

local ui = require("pk.ui")
ui.debug = true   -- development only: show how much each click redraws

local clicks = 0

local function view()
  return ui.column {
    ui.text("Clicks: " .. clicks),
    ui.row {
      ui.button("+1", function() clicks = clicks + 1 end),
      ui.button("Reset", function() clicks = 0 end),
    },
  }
end

ui.run(view)
