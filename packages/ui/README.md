# ui

A library for graphical programs on OpenComputers. You describe what
the screen shows; the library lays it out, draws it, reacts to clicks
and redraws only what changed.

![ui-website, an example program built with ui](../ui-examples/docs/website.png)

Version 0.1.1, a prototype: the API may still change.
Target: OpenComputers 1.8.8 with OpenOS. Tested in Ocelot (OpenOS 1.8.9,
GPU tier 3, 160x50); not yet tested in game, nor on tier 1 or 2.

## Hello world

```lua
local ui = require("pk.ui")

local count = 0

local function view()
  return ui.column { variant = "card", gap = 1,
    ui.text("Counter", {variant = "title"}),
    ui.text(tostring(count), {size = "xl"}),
    ui.row {
      ui.button("-1", function() count = count - 1 end),
      ui.button("+1", function() count = count + 1 end, {variant = "primary"}),
      ui.button("Reset", function() count = 0 end, {variant = "danger"}),
    },
  }
end

ui.run(view)
```

This is the `counter` package. More examples: the `ui-examples` package
(`ui-website`, `ui-defaults`, `ui-buttons`, `ui-bigtext`).

## How it works

- **State** is plain Lua variables of your program (`count`).
- **`view()`** returns a description of the screen for the current
  state: a tree of elements. It draws nothing itself.
- **`ui.run(view)`** draws it. A click on a button calls its function;
  then `view()` is called again, the new tree is compared with the old one
  and only what changed is redrawn. Any key quits.

Every frame goes through three passes: *measure* (inside out: how much
space does each element need), *place* (outside in: each element gets
its rectangle) and *draw*.

## Elements

| Element | Use |
| --- | --- |
| `ui.text(s, options)` | one line of text, normal or big |
| `ui.button(label, onClick, options)` | a coloured block that reacts to clicks |
| `ui.column { options, children... }` | children from top to bottom |
| `ui.row { options, children... }` | children from left to right |
| `ui.spacer(grow)` | empty, takes a share of the free space (default 1) |
| `ui.screen { options, children... }` | the outermost column, fills the screen; added automatically if `view()` returns something else |

Containers take one table: the children in its list part, the options
as named fields.

### Options of every element

| Option | Meaning |
| --- | --- |
| `fg`, `bg` | text and background colour: a number (`0xFF0000`) or a colour name of the theme (`"primary"`). Inherited by children. |
| `grow` | share of the free space in the direction of the parent; two children with `grow = 1` get half each |
| `variant` | a named look from the theme, see below |
| `visibleFrom`, `hiddenFrom` | `"md"`: show the element only from that breakpoint up, or only below it; hidden, it takes no space |

### Small and big screens

The theme names breakpoints by the size of the screen in characters,
width and height (D29): `breakpoints = { md = { 80, 20 }, lg = { 120, 40 } }`,
about tier 2 and tier 3. A breakpoint is reached when the screen is at
least that wide and that tall; below all of them is `base` (tier 1,
50 x 16). Any option may give a value per breakpoint, on an element or
in a theme:

```lua
ui.button("Save", save, { size = { base = "sm", md = "lg" } })
ui.text("Heat", { visibleFrom = "md" })        -- not on tier 1
local length = ui.from("md") and 30 or 20       -- the app's own values
```

The largest breakpoint reached that has a value counts, otherwise
`base`. The breakpoint is the one of the resolution when the app starts
and stays until it ends. The default theme makes buttons `sm`, titles
`md` and the padding of cards smaller below `md`. If a view does not fit
at all, the ui says how much space it needs instead of showing it cut
off.

### Containers: `column`, `row`, `screen`

| Option | Meaning |
| --- | --- |
| `gap` | space between children (theme: column 0, row 1) |
| `padding` | space inside: a number, or `{vertical, horizontal}` because a cell is about twice as tall as wide |
| `align` | across the direction: `"start"` (default), `"center"`, `"end"`, `"stretch"` |
| `border` | lines `"single"`, `"double"`, `"thick"`, `"round"`, or half blocks `"full"`, `"half"`. Lines suit containers without `bg`; half blocks lie flush against a filled area. |
| `title` | text in the top border |
| `radius` | round corners: `"sm"`, `"md"`, `"lg"`, `"full"` or a number |

When there is not enough space, children are placed in order and the
last ones are cut off (#29).

### `text`

| Option | Meaning |
| --- | --- |
| `size` | `"md"` (1 row, the font of the screen), `"lg"` (2 rows, 3 cells per character), `"xl"` (4 rows, 6 cells), `"xxl"` (8 rows, 12 cells) |

Big text is drawn from pixel fonts with braille characters or half
blocks; it has ASCII, `ÄÖÜäöüß` and `°`. Other characters show as `?`.

### `button`

| Option | Meaning |
| --- | --- |
| `size` | `"sm"` (1 row), `"md"` (half a cell above and below the label), `"lg"` (3 full rows) |
| `padding` | space around the label (theme `{0, 2}`) |
| `radius` | round corners; on `sm`, `"full"` gives a pill `◖ label ◗`; `false` is square |
| `edge` | `true`: a darker bottom edge, like a key |

The whole rectangle reacts to clicks.

## Look: themes

Apps say *what* an element is (`variant = "danger"`); the theme decides
how it looks. The default theme is neutral, flat and dark.

| Variant | Of | Look |
| --- | --- | --- |
| `default`, `primary`, `danger`, `neutral` | button | grey, accent colour, red, a second grey |
| `card` | column, row | a filled area with padding and round corners |
| `muted` | text | less important text |
| `title` | text | big text (`size = "lg"`) |

Colour names of the default theme: `page`, `surface`, `raised`, `text`,
`muted`, `primary`, `danger`, `neutral`, `onColor`, `track` (the empty
part of a bar).

A value is looked up in these layers, the highest first (D22, D24):

1. the option on the element
2. the app's own theme: `ui.run(view, {theme = {...}})`
3. `/etc/pk/theme.user.cfg`: the user's changes
4. the themes listed in `/etc/pk/theme.cfg`, e.g. `{ use = { "light" } }`,
   from `/usr/share/pk/themes/<name>.cfg`
5. the default theme, `/usr/lib/pk/ui/themes/default.cfg`

Each layer names only what it changes. Theme files are Lua tables in the
format of the default theme; copy it to start your own. The ui ships a
light theme: put `{ use = { "light" } }` into `/etc/pk/theme.cfg`. The
theme is read when a program starts.

GPUs of tier 1 and 2 have fewer colours: 2 (1 bit) and a palette of 16
with only four greys (4 bit). A theme may say how it looks there, in a
part per colour depth (D28):

```lua
{
  colors = { raised = 0x4B4B4B },
  depth = {
    [4] = { colors = { raised = 0xCCCCCC } },   -- tier 2
  },
}
```

The ui asks the GPU for its depth at start. In each layer, first its
normal values count, then its part for that depth. A theme needs a part
only for what it changes itself; the rest comes from the layers below.

## `ui.run(view, options)`

| Option | Meaning |
| --- | --- |
| `theme` | the app's own theme (layer 2) |
| `every` | seconds: also call `view()` this often and redraw what changed, for values that change on their own (a clock, a reactor); clicks do not hold it back |
| `fit` | `true`: while the app runs, the screen gets the smallest resolution its content fits in, with the same aspect ratio as before. Everything gets as big as the screen allows, without new black edges; e.g. reactor-ui needs 74×23 and gets that on a tier 3 screen (160×50), about twice as big. If the content grows, the resolution grows too; the old one comes back at the end. |
| `debug` | `true`: the bottom right corner shows how many elements a click redrew |

## Not yet

Text wrapping (#30), scrolling and shrinking (#29), element states such
as pressed or disabled (#27), elements of your own (#37), reacting to
screen size changes (#28), switching the theme while programs run (#34).
All ideas: issues under #3.

## Install

There is no installer yet (#2). Copy the files as listed in
`package.cfg`: `ui.lua` to `/usr/lib/pk/ui.lua`, the rest to
`/usr/lib/pk/ui/`, `themes/light.cfg` to `/usr/share/pk/themes/`.
After replacing the library, `reboot`: `require` keeps loaded libraries
until then.

## Files

| File | Module | Content |
| --- | --- | --- |
| `ui.lua` | `pk.ui` | what apps load; `ui.run`, redraw |
| `element.lua` | `pk.ui.element` | the base of every element |
| `theme.lua` | `pk.ui.theme` | loading and merging themes |
| `shape.lua` | `pk.ui.shape` | filled areas with round corners |
| `font.lua`, `font16.lua` | `pk.ui.font`, `pk.ui.font16` | big text: 5x8 and hand drawn 10x16 glyphs |
| `layout/` | `pk.ui.layout.*` | container, column, row, screen, spacer |
| `elements/` | `pk.ui.elements.*` | text, button |
| `themes/` | | `default.cfg`, `light.cfg` |
