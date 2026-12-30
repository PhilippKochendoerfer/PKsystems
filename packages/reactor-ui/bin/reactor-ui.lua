-- reactor-ui: shows and switches the reactor regulation. See: man reactor-ui
-- The regulation itself runs in reactord (package reactor); this program
-- only shows it, so the reactor goes on being regulated after it quits.
-- Any key quits.

local ui = require("pk.ui")
local reactor = require("pk.reactor")

local fmt = reactor.format
local BAR = 30 -- cells

local problem = nil -- why the last click did nothing

-- A bar of BAR cells, percent of it in colour.
local function bar(percent)
  local n = math.max(0, math.min(BAR, math.floor(BAR * percent / 100 + 0.5)))
  return ui.row { gap = 0,
    ui.text(string.rep("█", n), { fg = "primary" }),
    ui.text(string.rep("█", BAR - n), { fg = "raised" }),
  }
end

local function line(label, ...)
  return ui.row { ui.text(string.format("%-9s", label), { variant = "muted" }), ... }
end

local function change(changes)
  local ok, why = reactor.change(changes)
  problem = not ok and why or nil
end

-- Moves the target (auto) or the rods (manual) by d.
local function nudge(c, d)
  return function()
    if c.mode == "manual" then
      change({ level = (c.level or c.status.rods or 0) + d })
    else
      change({ target = c.target + d })
    end
  end
end

-- Changes the response of auto mode by d seconds.
local function respond(c, d)
  return function()
    change({ response = c.response + d })
  end
end

local function buttons(c)
  local manual = c.mode == "manual"
  local value = manual and (c.level or c.status.rods or 0) or c.target
  local modes = ui.row { align = "center",
    ui.button("Auto", function() change({ mode = "auto" }) end,
      { variant = manual and "default" or "primary" }),
    ui.button("Manual", function() change({ mode = "manual" }) end,
      { variant = manual and "primary" or "default" }),
    ui.text(manual and "   Rods  " or "   Target", { variant = "muted" }),
    ui.button("-10", nudge(c, -10)),
    ui.button("-1", nudge(c, -1)),
    ui.text(string.format("%3d %%", value)),
    ui.button("+1", nudge(c, 1)),
    ui.button("+10", nudge(c, 10)),
  }
  if manual then
    return modes
  end
  -- auto mode: how fast it makes up a gap
  return ui.column { gap = 1, modes,
    ui.row { align = "center",
      ui.text("Response", { variant = "muted" }),
      ui.button("-10", respond(c, -10)),
      ui.text(string.format("%4d s", c.response)),
      ui.button("+10", respond(c, 10)),
      ui.text("faster - calmer", { variant = "muted" }),
    },
  }
end

local function view()
  local c = reactor.running
  local title = ui.text("Reactor", { variant = "title" })
  if not c then
    return ui.screen { padding = { 1, 2 }, gap = 1,
      title,
      ui.column { variant = "card",
        ui.text("The regulation (reactord) does not run."),
        ui.text("Start it in the shell: reactor on", { variant = "muted" }),
      },
      ui.text("Any key quits.", { variant = "muted" }),
    }
  end

  local s = c.status
  local rows = { variant = "card", gap = 1 }
  if s.error and not s.stored then
    rows[#rows + 1] = ui.text("Problem: " .. s.error)
  else
    local filled = 100 * s.stored / s.capacity
    rows[#rows + 1] = line("Buffer", bar(filled),
      ui.text(string.format("%3d %%", math.floor(filled + 0.5))),
      ui.text(c.mode == "auto" and ("target " .. c.target .. " %") or "", { variant = "muted" }))
    rows[#rows + 1] = line("Rods", bar(s.rods), ui.text(string.format("%3d %% in", s.rods)))
    rows[#rows + 1] = ui.column {
      line("Produced", ui.text(fmt(s.produced) .. " RF/t"),
        ui.text(s.used and ("  used " .. (s.full and "at most " or "") .. fmt(s.used) .. " RF/t") or "",
          { variant = "muted" })),
      line("", ui.text(s.full and "The buffer is full: what is not used is lost." or "",
        { fg = "danger" })),
      line("Yield", ui.text(s.efficiency and (fmt(s.efficiency) .. " RF per mB of fuel") or "-")),
      line("Heat", ui.text("fuel " .. fmt(s.fuelTemperature) .. " °C, casing "
        .. fmt(s.casingTemperature) .. " °C")),
      line("Fuel", ui.text(fmt(s.fuel) .. " of " .. fmt(s.fuelMax) .. " mB, waste "
        .. fmt(s.waste) .. " mB")),
      line("Reactor", ui.text(s.active and "active" or "off"),
        ui.text(c.sim and "(simulated)" or "", { variant = "muted" })),
    }
    if s.error then
      rows[#rows + 1] = ui.text("Problem: " .. s.error, { fg = "danger" })
    end
  end
  rows[#rows + 1] = buttons(c)

  return ui.screen { padding = { 1, 2 }, gap = 1,
    title,
    ui.column(rows),
    ui.text(problem or "Any key quits; the regulation goes on.",
      problem and { fg = "danger" } or { variant = "muted" }),
  }
end

-- fit: as big as the screen allows.
ui.run(view, { every = 1, fit = true })
