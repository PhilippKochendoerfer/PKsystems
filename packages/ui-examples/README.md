# ui-examples

Example programs that show what the `ui` library can do. Each sets no
colour of its own; everything comes from the theme. Add `light` after
the name for the light colours, e.g. `ui-website light`. Any key quits.

Version 0.1.1. Needs `ui` 0.1.0. Tested in Ocelot (tier 3, 160x50), not
yet in game.

| Program | Shows |
| --- | --- |
| `ui-website` | a typical small website or app: header with navigation, hero, feature cards, big numbers, a product list with a cart, an about page and a footer |
| `ui-defaults` | buttons in every variant, cards and muted text, all with the defaults |
| `ui-buttons` | the button sizes `compact`, `normal`, `large`, with and without `edge`, each next to a card |
| `ui-bigtext` | the text sizes `normal`, `large`, `huge`, `giant` and the characters of the font |

## Pictures

`ui-website`, dark and light:

![ui-website](docs/website.png)

![ui-website light](docs/website-light.png)

`ui-website` on the page Products, after two clicks on Add to cart (the
yellow box at the bottom right is the program's own count of redrawn
elements):

![ui-website, products](docs/website-products.png)

`ui-defaults`, dark and light:

![ui-defaults](docs/defaults.png) ![ui-defaults light](docs/defaults-light.png)

`ui-buttons`:

![ui-buttons](docs/buttons.png)

`ui-bigtext`:

![ui-bigtext](docs/bigtext.png)

The pictures are made by [tools/render](../../tools/render/README.md)
from the programs themselves.

Installed files: `<name>.lua` to `/usr/bin/ui-<name>.lua`, and a manual
page per program, `man/ui-<name>` to `/usr/man/ui-<name>`
(`man ui-website` in game).
