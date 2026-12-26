-- pk.ui.layout.spacer: empty space that takes the free space, e.g. to
-- push a button to the right end of a row.
--   ui.spacer(grow)  grow: share of the free space, default 1

local E = require("pk.ui.element")

local spacer = E.extend(E.element)
spacer.kind = "spacer"

function spacer:countDrawing()
  return 0                                   -- draws nothing
end

local function new(grow)
  return setmetatable({grow = E.growOf(grow or 1, 3)}, spacer)
end

return {proto = spacer, new = new}
