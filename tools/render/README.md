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
the program drew.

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

- **Colours:** as a GPU of tier 3 stores them: 16 greys and a cube of
  6 x 8 x 5 colours, a colour rounded to the nearest by OpenComputers'
  weighting of red, green and blue (read in OpenComputers master-MC1.12,
  `util/PackedColor.scala`).
- **Characters:** the glyphs of OpenComputers' `font.hex`, the font the
  game draws with (read in the same source).
- **Not imitated:** wide characters, palettes changed by a program,
  screens of tier 1 and 2, and anything but the GPU calls, files and
  events the ui library uses. Not yet compared side by side with
  Ocelot.
