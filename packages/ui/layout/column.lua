-- pk.ui.layout.column: lays out its children from top to bottom.
--   ui.column { options..., child, child, ... }
-- Options: see container.

local E = require("pk.ui.element")
local container = require("pk.ui.layout.container")

local column = E.extend(container.proto)
column.kind = "column"

local function new(t)
  return container.new(column, t)
end

return {proto = column, new = new}
