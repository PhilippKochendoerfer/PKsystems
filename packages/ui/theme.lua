-- pk.ui.theme: how elements look (D22). Apps say what an element is
-- (e.g. a button with variant = "danger"); the theme says how that looks.
--
-- Layers, highest first; each changes only the values it names:
--   1. options on an element             (e.g. bg = 0x000080)
--   2. the app's own theme               ui.run(view, {theme = ...})
--   3. /etc/pk/theme.user.cfg            the user's changes
--   4. the themes chosen in /etc/pk/theme.cfg, in this order, e.g.
--        { use = { "dark", "big-buttons" } }
--      Theme packages install /usr/share/pk/themes/<name>.cfg; installing
--      one does not switch it on, the list in theme.cfg does.
--   5. /usr/lib/pk/ui/themes/default.cfg  the default theme of the ui
-- Layers 2 to 5 are merged into one theme when an app starts. What a
-- theme contains is described in themes/default.cfg.
--
-- Lower colour depths (D28): a theme may have a part per depth, e.g.
--   depth = { [4] = { colors = { raised = 0xCCCCCC } } }
-- For each layer, from 5 up to 2, first its normal values are taken,
-- then its part for the GPU's depth (1 or 4), if it has one. A theme
-- needs such a part only for the values it changes itself.

local serialization = require("serialization")

local M = {}

M.DEFAULT_FILE = "/usr/lib/pk/ui/themes/default.cfg"
M.THEMES_DIR = "/usr/share/pk/themes/"
M.CHOICE_FILE = "/etc/pk/theme.cfg"
M.USER_FILE = "/etc/pk/theme.user.cfg"

-- A table with a list part (e.g. padding = {0, 1}) is one value: it
-- replaces the old one as a whole instead of being merged.
local function isValue(t)
  return type(t) ~= "table" or t[1] ~= nil
end

-- A new table: base, with everything that over names replaced or, for
-- tables, merged.
function M.merge(base, over)
  local result = {}
  for k, v in pairs(base or {}) do result[k] = v end
  for k, v in pairs(over or {}) do
    if not isValue(v) and not isValue(result[k]) then
      result[k] = M.merge(result[k], v)
    else
      result[k] = v
    end
  end
  return result
end

-- Read a theme file: one Lua table, as written by the serialization
-- library. A missing file is no error: that layer is simply empty.
function M.readFile(path)
  local file = io.open(path, "r")
  if not file then return nil end
  local text = file:read("*a")
  file:close()
  local t, reason = serialization.unserialize(text)
  if type(t) ~= "table" then
    error("cannot read theme " .. path .. ": " .. tostring(reason), 0)
  end
  return t
end

-- One layer on top of theme: its normal values, then its part for this
-- colour depth. The parts themselves are not kept in the result.
function M.apply(theme, layer, depth)
  if not layer then return theme end
  local normal = {}
  for k, v in pairs(layer) do
    if k ~= "depth" then normal[k] = v end
  end
  theme = M.merge(theme, normal)
  local part = type(layer.depth) == "table" and layer.depth[depth]
  if part then theme = M.merge(theme, part) end
  return theme
end

-- The theme an app runs with: all layers from 5 up to 2, for a GPU of
-- this colour depth (1, 4 or 8; default 8).
function M.load(appTheme, depth)
  depth = depth or 8
  local default = M.readFile(M.DEFAULT_FILE)
  if not default then
    error("default theme missing: " .. M.DEFAULT_FILE ..
          " (is the ui package installed completely?)", 0)
  end
  local theme = M.apply({}, default, depth)
  local choice = M.readFile(M.CHOICE_FILE) or {}
  for _, name in ipairs(choice.use or {}) do
    local path = M.THEMES_DIR .. name .. ".cfg"
    local t = M.readFile(path)
    if not t then
      error("theme '" .. tostring(name) .. "' is chosen in " .. M.CHOICE_FILE ..
            " but not installed (" .. path .. ")", 0)
    end
    theme = M.apply(theme, t, depth)
  end
  theme = M.apply(theme, M.readFile(M.USER_FILE), depth)
  theme = M.apply(theme, appTheme, depth)
  return theme
end

-- A colour: a number stays as it is, a name is looked up in the theme.
function M.color(theme, v)
  if v == nil or type(v) == "number" then return v end
  local c = theme.colors[v]
  if c == nil then error("unknown colour: " .. tostring(v), 0) end
  return c
end

return M
