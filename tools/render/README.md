# render

Makes the pictures in the documentation from the programs themselves,
on the PC: no Minecraft, no Ocelot, no screenshots.

![counter](../../packages/counter/docs/counter.png)

## Use

Needs Python 3 with [lupa](https://pypi.org/project/lupa/) (Lua for
Python) and [Pillow](https://pypi.org/project/pillow/):

```sh
pip install lupa pillow
python tools/render/render.py            # all pictures
python tools/render/render.py website    # those whose name starts with website
python tools/render/render.py --tier 2 reactor   # as on tier 2, see below
```

The first run downloads the font of OpenComputers (`font.hex`, 4.9 MB)
into `tools/render/.cache/`, which git ignores.

Render again after changing a program, the ui library or a theme, and
commit the pictures with the change.

## Shots

[shots.py](shots.py) lists the pictures: which program, with which
arguments, on which screen size, which buttons to click before, and
where the picture goes (`packages/<name>/docs/`, D23). For example:

```python
{"name": "counter", "program": "/usr/bin/counter.lua", "size": (160, 50),
 "steps": ["+1", "+1", "+1"], "crop": True,
 "out": "packages/counter/docs/counter.png"},
```

A step `"+1"` clicks the first place on the screen where the text `+1`
stands; `(x, y)` clicks a cell. `crop` cuts the picture down to what
the program drew. `tier` draws a shot as on a GPU and screen of tier 1
or 2 instead of 3; `before` is Lua code run before the program, e.g. to
start a simulated reactor for `reactor-ui`.

## Lower tiers

`--tier 1` or `--tier 2` draws the chosen shots with the colours and
the largest screen of that tier, into `tools/render/.cache/tier<N>/`,
so the pictures in the documentation stay as they are. For checking
how a program looks on a smaller computer.

## How it works

`render.py` runs the program in Lua (lupa) with a small imitation of
OpenOS:

- a GPU that keeps every character and colour of the screen,
- the files of all packages at the places their `package.cfg` installs
  them to, read straight from the repository,
- `event.pull`, which takes a picture of the screen and then hands the
  program the next click from the shot, or a key press to quit.

Then it draws each cell with the font of OpenComputers, 8x16 pixels per
character.

How close it is, and how that is known:

- **Colours:** as a GPU stores them, a colour rounded to the nearest by
  OpenComputers' weighting of red, green and blue (read in
  OpenComputers master-MC1.12, `util/PackedColor.scala`). Tier 3: 16
  greys and a cube of 6 x 8 x 5 colours. Tier 2: a palette of 16
  colours. Tier 1: black for the colour 0, white for any other (white
  is `monochromeColor` in the default `application.conf`).
- **Sizes per tier:** 50 x 16, 80 x 25 and 160 x 50 characters
  (`Settings.scala`, same source).
- **Characters:** the glyphs of OpenComputers' `font.hex`, the font the
  game draws with (read in the same source).
- **Not imitated:** wide characters, palettes changed by a program,
  and anything but the GPU calls, files and
  events the ui library uses. Not yet compared side by side with
  Ocelot.
