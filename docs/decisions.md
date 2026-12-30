# Decisions

What currently applies to PKsystems. Ideas and open questions live in
GitHub issues; once decided, they are recorded here. A decision that is
replaced is marked "superseded", never deleted.

## D1 Build on OpenOS
2026-12-25. We build on OpenOS, not on a custom operating system.
Shared code ("core"), services and permissions are added only when needed.
Why: native OpenOS programs must keep working; a custom OS would have to
re-implement the OpenOS libraries.

## D2 One repository, versioned packages
2026-12-25. One repository holds the current version of everything.
Every package has its own folder and its own version number.
Tested states get a git tag named `<package>-v<version>`, e.g. `reactor-v1.2.0`.

## D3 Name and language
2026-12-25. Everything is published under the fictional company PKsystems.
All repository content is in English.

## D4 Ocelot saves stay local
2026-12-25. Ocelot save states are never committed.

## D5 Target version
2026-12-25. Target: OpenComputers 1.8.8 for Minecraft 1.12.2.
That version matters; others are not supported on purpose.

## D6 Roles are for usability, not security
2026-12-25. Roles only change what the interface offers (e.g. admins see
more buttons). We do not protect against players who deliberately work
around them. Why: fun server; OpenOS cannot isolate programs anyway.

## D7 Where things are tracked
2026-12-25. Decisions: this file. Ideas and questions: GitHub issues with
the labels `idea` and `question`, grouped under one parent issue per
building block of the dependency tree.

## D8 Three surfaces
2026-12-25. The surfaces are called `desktop`, `mobile` and `terminal`.

## D9 Native programs in windows
2026-12-25. Unmodified OpenOS programs run inside windows. Core feature.

## D10 One kind of window content
2026-12-25. The window manager does not distinguish between native OpenOS
programs and apps built with our ui library.

## D11 OpenOS is adapted only at runtime
2026-12-25. OpenOS files are never changed. Where we need to hook into
OpenOS, our own code replaces functions in memory, only while one of our
surfaces runs, and restores them afterwards. A reboot always restores plain
OpenOS.

## D12 Package-ready from the start
2026-12-25. Every package has a description file (name, version,
dependencies, files) from day one.

## D13 Everything is a package
2026-12-25. ui, surfaces, apps and the package manager itself are packages
that depend on each other. Bundles (e.g. a full desktop setup) are packages
without code of their own; they only list dependencies.

## D14 Drawing and input principles
2026-12-25.
- Every window draws into its own GPU buffer; the window manager
  combines the buffers and shows the result.
- The window manager receives mouse and keyboard input first and passes
  it to the right window.
- Only what changed is redrawn.
- UI flows one way: data → layout → image. To change the image, change
  the data and redraw.

## D15 Package description fields
2026-12-26. A package description has five fields:
- `name`: unique, lowercase, no spaces
- `version`: see D16
- `description`: one line
- `depends`: package name → minimum version, e.g. `{ ui = "1.3.0" }`
- `files`: path in the repository → path on the computer
A bundle has no `files`. Further fields are added only when needed.
File name and format: D18. Install locations: D19.

## D16 Semantic versioning
2026-12-26. Versions are `MAJOR.MINOR.PATCH`. A bug fix raises PATCH,
a new feature raises MINOR, removing or changing existing behaviour
raises MAJOR. While MAJOR is 0, MINOR takes the role of MAJOR.
A dependency `ui = "1.3.0"` therefore means at least 1.3.0 and below
2.0.0; `ui = "0.3.0"` means at least 0.3.0 and below 0.4.0.

## D17 One installed version per package
2026-12-26. A computer has at most one version of each package installed.
Why: Lua loads a module once per name, memory is scarce, and the window
manager and apps talk through the same ui library.
If a package changes so much that old apps should keep the old one,
the new one becomes a new package with its own name (e.g. `ui2`).

## D18 Package description file
2026-12-26. Every package folder has a file `package.cfg` at its top.
It contains one Lua table, readable with OpenOS's `serialization` library.

## D19 Install locations and namespace
2026-12-26.
- Libraries are installed under `/usr/lib/pk/` and loaded with
  `require("pk.<name>")`, e.g. `require("pk.ui")`.
- Programs are installed to `/usr/bin/` under short names,
  e.g. `desktop`. The package manager command is `pk`.
- OpenOS's own `/lib` and `/bin` are never touched.
- In the repository every package is a folder `packages/<name>/`, and
  nothing else lives under `packages/`. All packages sit side by side;
  whether a file is a library or a program follows from its install
  path in `files`.

## D20 Smooth with default settings
2026-12-26. PKsystems must run smoothly with OpenComputers' default
configuration (call budget, bitblt cost, video memory). Servers may raise
the limits, but we never depend on that.
Why: then it runs everywhere, including Ocelot. Costs: `docs/opencomputers-costs.md`.

## D21 ui apps are plain OpenOS programs
2026-12-26. The ui library runs its own event loop and draws to the screen
like any OpenOS program; it has only one mode. Under a surface, the native
adapter redirects its input and drawing exactly as for any other native
program (way B, #18). For extras such as a window title, the ui may detect
a running surface and tell it directly.
Why: native programs in windows are a core feature (D9), so the adapter
must be reliable anyway. One path is simpler, and ui apps start from the
shell like any program.

## D22 Themes
2026-12-26. The ui decides how elements look through a theme; apps
describe only what an element is (e.g. a button with `variant = "danger"`).
- The theme belongs to the ui and works without any surface installed.
- Layers, highest first:
  1. options on an element (`border = "round"`)
  2. the app's own theme, given when the app starts
  3. `/etc/pk/theme.user.cfg`: the user's changes, never touched by
     the package manager
  4. ~~`/etc/pk/theme.cfg`: installed by a theme package~~
     superseded by D24
  5. the default theme built into the ui
  Each layer changes only the values it names.
- A theme has named colours, defaults per element kind and variants.
  Text and background colour are inherited by an element's children.
- No selectors as in CSS.
- Users set themes only for all apps (layers 3 and 4); there are no
  user settings per app. Developers make themes; an app that must look
  different brings its own (layer 2).
Why: all apps look the same and change together, a user's changes
survive updates, and an app can still deliberately look different.
Element states: #27.

## D23 Where documentation lives
2026-12-26.
- Each package documents itself: `packages/<name>/README.md`, with
  images and detailed reference in `packages/<name>/docs/`. It changes
  in the same commit as the code and shares the package's version.
- Every program comes with a manual page: a plain text file in
  `packages/<name>/man/`, installed to `/usr/man/<program>` and read in
  game with OpenOS's `man <program>`. Libraries may have one.
- `docs/` holds what concerns more than one package: decisions,
  OpenComputers knowledge and guides that combine several packages.
Why: documentation next to its code goes out of date less often,
GitHub shows a folder's README on its own, and manual pages make help
available in game, as OpenOS does for its own programs.

## D24 Several themes at once
2026-12-27. Changes layer 4 of D22.
- Theme packages install their theme to `/usr/share/pk/themes/<name>.cfg`.
  Installing a theme does not switch it on.
- `/etc/pk/theme.cfg` lists the themes in use, in order, e.g.
  `{ use = { "dark", "big-buttons" } }`; later ones change earlier ones.
- The default theme of the ui is a file in the same format:
  `/usr/lib/pk/ui/themes/default.cfg`.
Why: themes can be combined (a base theme plus additions), theme
packages never overwrite each other, and switching a theme means
editing one line.

## D25 Versions on work branches and main
2026-12-27. Adds to D16.
- A package's version changes only when something it installs changes:
  a file listed in `files` of its `package.cfg`. Changes only to its
  README, `docs/` or pictures keep the version, without a suffix
  (added 2026-12-28).
- On a work branch, the first commit that changes such a file sets the
  version to the planned next version, e.g. `0.1.3`, without a suffix
  (changed 2026-12-30; before, `-dev.1`, `-dev.2`, ... in the file).
- pk marks a package installed from a work branch (`--ref`, neither
  main nor a tag) as `0.1.3-dev` and keeps the branch; `pk list` shows
  both. As in semver, `0.1.3-dev` comes before `0.1.3`, so the release
  on main is offered as an update.
- The merge to main keeps the version: main has `0.1.3`. One merge, one
  version. Merges to main are squash merges.
- Tags never have a suffix: only tested states of main are tagged.
Why: main holds only finished states, each merge is one version, and
the tag `<package>-v<version>` of a tested state names exactly one
state of main. No commit is needed to drop a suffix before merging. A
version that changes only what is not installed would offer an update
that installs the same files again.

## D26 Everything can exist more than once
2026-12-28. No PKsystems service assumes it is the only one in the
world. Every server has a name; clients and services choose which one
they use, automatically only when there is exactly one.
Why: several players and bases run their own services side by side.

## D27 pk installs from main by default
2026-12-29. Without `--ref`, `--from` or `name@version`, pk installs,
updates, checks and searches the packages as they are on main. Tags
(D2) mark tested states and are used for `name@version`, e.g. to go
back to an older version.
Why: main counts as stable: it holds only finished versions (D25).

## D28 Themes for lower colour depths
2026-12-30. Adds to D22 and D24.
- A theme may contain a part for each lower colour depth, e.g.
  `depth = { [4] = { colors = { raised = 0xCCCCCC } }, [1] = {...} }`.
  It holds what a theme holds anywhere else: colours, defaults per
  element kind, variants.
- When an app starts, the ui asks the GPU for its colour depth
  (`gpu.getDepth()`: 1, 4 or 8). For each layer of D22, from the lowest
  up, it takes first the layer's normal values, then its part for this
  depth, if there is one. Depth 8 has no part of its own.
- A theme needs a part only for the values it changes itself; the rest,
  including the parts for lower depths, comes from the layers below.
- The default theme brings parts for 4 and 1, so apps look right on
  tier 1 and 2 without doing anything themselves. Apps still say only
  what an element is (`variant = "primary"`).
Why: at 4 bit the GPU has 16 fixed colours, with only four greys, so
the greys of the default theme all become 0x333333; at 1 bit anything
but 0 is white (read in OpenComputers master-MC1.12, PackedColor.scala,
seen in the renderer). Colours for tier 3 cannot be made to work on
lower tiers by rounding. A higher layer always wins, as everywhere in
D22, so a user's or an app's colour is never replaced unseen.

## D29 One size scale; layouts by screen width
2026-12-30. Adds to D22.
- Sizes have one scale of short names, as in Mantine: `xs`, `sm`, `md`,
  `lg`, `xl`, `xxl`. Button sizes are `sm` (one row), `md`, `lg`; text
  sizes `md` (the normal font), `lg`, `xl`, `xxl`; radius `sm`, `md`,
  `lg` and `full`. The old names (`compact`, `normal`, `large`, `huge`,
  `giant`, `small`, `medium`) are gone, without a transition.
- The theme names breakpoints by width and height in characters:
  `breakpoints = { md = { 80, 20 }, lg = { 120, 40 } }`; a breakpoint
  is reached when the resolution is at least that wide and at least that
  tall; below all of them is `base`. The ui takes the resolution when the
  app starts and keeps that breakpoint until the app ends, also when
  `fit` changes the resolution, so nothing jumps while it runs (width
  and height: changed the same day; before, width only).
- Any option, on an element or in a theme, may give a value per
  breakpoint: `size = { base = "sm", md = "md" }`. The largest named
  breakpoint that the width reaches counts; `base` is the value below
  all of them. A table with a list part (`padding = {1, 2}`) is still
  one value.
- `visibleFrom = "md"` and `hiddenFrom = "md"` show an element only from
  that breakpoint up, or only below it; a hidden element takes no space.
- Apps can ask for their own values: `ui.from("md")` is true from that
  breakpoint up.
- If a view still does not fit, the ui says what it needs instead of
  showing it cut off.
Why: one view per app, decided at each element, so what is added later
is written once. Breakpoints in the theme move with it: a theme with
bigger buttons can move them too. Tier 1 has 50 x 16 characters,
tier 2 80 x 25, tier 3 160 x 50 (read in OpenComputers master-MC1.12,
Settings.scala), so the default breakpoints fall between the tiers,
with room for resolutions a little smaller. Width and height, because a
screen's resolution can take other shapes: GPU and screen accept any
width and height up to the largest width, as long as the cells are no
more than in the largest resolution, e.g. 100 x 80 on tier 3 (read in
the same source, GraphicsCard.scala and TextBuffer.scala).
