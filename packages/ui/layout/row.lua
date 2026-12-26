-- pk.ui.layout.row: lays out its children from left to right.
--   ui.row { options..., child, child, ... }
-- Options: see container. Default gap: 1.

local E = require("pk.ui.element")
local container = require("pk.ui.layout.container")

local row = E.extend(container.proto)
row.kind = "row"
row.vertical = false

local function new(t)
  return container.new(row, t, 1)
end

return {proto = row, new = new}
