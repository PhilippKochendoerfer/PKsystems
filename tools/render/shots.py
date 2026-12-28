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
  out      the picture, or a list of pictures: the last screens, one
           per picture (with "shot" in steps for the earlier ones)
"""

TIER3 = (160, 50)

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
    {"name": "bigtext", "program": "/usr/bin/ui-bigtext.lua", "size": TIER3, "crop": True,
     "out": "packages/ui-examples/docs/bigtext.png"},
]
