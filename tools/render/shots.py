"""The pictures render.py makes.

Each shot runs one program:
  name     to pick shots on the command line
  program  where package.cfg installs it, e.g. /usr/bin/counter.lua
  args     its arguments, e.g. ["light"]
  size     the screen in characters; (160, 50) is the largest of a GPU
           and screen of tier 3, what OpenOS sets at start
  steps    what happens before the picture: "<text>" clicks the first
           place where that text is on the screen, (x, y) clicks there,
           "shot" keeps the screen as it is for a picture
  crop     True: only the part the program drew, with a small margin
  tier     the GPU and screen: 1, 2 or 3 (default); sets the colour
           depth and the largest size
  before   Lua code run before the program, e.g. to start a simulation
  themes   the themes chosen in /etc/pk/theme.cfg, e.g. ["light"]
  out      the picture, or a list of pictures: the last screens, one
           per picture (with "shot" in steps for the earlier ones)
"""

TIER3 = (160, 50)

# reactord with a simulated reactor, after two minutes of regulation
REACTOR_SIM = """
local reactor = require("pk.reactor")
local t = 0
local clock = function() return t end
local r = require("pk.reactor.sim").new({ clock = clock, stored = 4500000 })
local c = reactor.new({ find = function() return r end, clock = clock })
c.sim = r
for _ = 1, 120 do t = t + 1; c:step() end
reactor.running = c
"""

SHOTS = [
    {"name": "counter", "program": "/usr/bin/counter.lua", "size": TIER3,
     "steps": ["+1", "+1", "+1"], "crop": True,
     "out": "packages/counter/docs/counter.png"},

    {"name": "website", "program": "/usr/bin/ui-website.lua", "size": TIER3,
     "out": "packages/ui-examples/docs/website.png"},
    {"name": "website-light", "program": "/usr/bin/ui-website.lua", "args": ["light"],
     "size": TIER3, "out": "packages/ui-examples/docs/website-light.png"},
    {"name": "website-products", "program": "/usr/bin/ui-website.lua", "size": TIER3,
     "steps": ["Products", "Add to cart", "Add to cart"],
     "out": "packages/ui-examples/docs/website-products.png"},
    {"name": "defaults", "program": "/usr/bin/ui-defaults.lua", "size": TIER3, "crop": True,
     "out": "packages/ui-examples/docs/defaults.png"},
    {"name": "defaults-light", "program": "/usr/bin/ui-defaults.lua", "args": ["light"], "crop": True,
     "size": TIER3, "out": "packages/ui-examples/docs/defaults-light.png"},
    {"name": "buttons", "program": "/usr/bin/ui-buttons.lua", "size": TIER3, "crop": True,
     "out": "packages/ui-examples/docs/buttons.png"},
    {"name": "reactor-ui", "program": "/usr/bin/reactor-ui.lua", "size": TIER3,
     "before": REACTOR_SIM, "out": "packages/reactor-ui/docs/reactor-ui.png"},
    {"name": "reactor-ui-light", "program": "/usr/bin/reactor-ui.lua", "size": TIER3,
     "before": REACTOR_SIM, "themes": ["light"],
     "out": "packages/reactor-ui/docs/reactor-ui-light.png"},
    {"name": "bigtext", "program": "/usr/bin/ui-bigtext.lua", "size": TIER3, "crop": True,
     "out": "packages/ui-examples/docs/bigtext.png"},
]
