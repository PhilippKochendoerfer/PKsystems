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
