-- pk.ui.layout.screen: the outermost element of an app. Always fills
-- the whole screen and lays out its children like a column. Only needed
-- to set something for the whole app; otherwise ui.run wraps the app's
-- element in a default screen.
--   ui.screen { options..., child, child, ... }
--   title    the app's name (later shown by a window manager)
-- Other options: see container.

local E = require("pk.ui.element")
local container = require("pk.ui.layout.container")
local column = require("pk.ui.layout.column")

local screen = E.extend(column.proto)
screen.kind = "screen"

function screen:measure(theme, isRoot)
  if not isRoot then
    error("ui.screen must be the outermost element", 0)
  end
  column.proto.measure(self, theme)
end

local function new(t)
  return container.new(screen, t)
end

return {proto = screen, new = new}
