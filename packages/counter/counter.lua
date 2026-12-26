-- counter: the smallest pk.ui app, a "hello world".
--   count    the state
--   view()   describes the screen for the current state
--   a click  changes the state; pk.ui then calls view() again and
--            redraws what changed
-- No colour is set here: everything comes from the theme. Any key quits.

local ui = require("pk.ui")

local count = 0

local function view()
  return ui.column { variant = "card", gap = 1,
    ui.text("Counter", {variant = "title"}),
    ui.text(tostring(count), {size = "huge"}),
    ui.row {
      ui.button("-1", function() count = count - 1 end),
      ui.button("+1", function() count = count + 1 end, {variant = "primary"}),
      ui.button("Reset", function() count = 0 end, {variant = "danger"}),
    },
  }
end

ui.run(view)
