# pk

The package manager of PKsystems: installs, updates, removes, finds and
packs packages of this repository on an OpenComputers machine (#11).

Version 0.1.3. Needs OpenOS; an internet card for GitHub. In game:
`man pk`.

- [First install](#first-install)
- [Commands](#commands)
- [Where packages come from](#where-packages-come-from)
- [install](#install) · [update](#update) · [uninstall](#uninstall) ·
  [search](#search) · [list and check](#list-and-check)
- [pack: packages on a disk](#pack-packages-on-a-disk)
- [Services](#services)
- [Development versions](#development-versions)
- [What is installed](#what-is-installed)

## First install

`pk` installs itself. Download it once to `/tmp` (a folder that always
exists), then let it install itself properly:

```sh
wget -f https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/main/packages/pk/pk.lua /tmp/pk.lua
/tmp/pk.lua install pk
```

Or from a disk that `pk pack --installer` wrote: insert it and type
`install`.

## Commands

```sh
pk install ui-examples            # also installs ui, which it needs
pk install counter@0.1.0          # a given tested version (tag)
pk install --ref=dns-new dns      # as on a work branch
pk install --from=/home/packages counter
pk update                         # newest compatible versions
pk update --stable                # development versions back to tested ones
pk uninstall --deps ui-examples   # and ui, if nothing else needs it
pk search ui                      # find packages
pk list
pk check --on                     # notice of updates at shell start
pk pack --installer /mnt/abc counter   # counter and ui onto a disk
```

After installing or updating a library, `reboot`: `require` keeps
loaded libraries until then.

## Where packages come from

| Source | Used by | What |
|---|---|---|
| GitHub main | `install`, `update`, `check`, `search`; `pack --github` (default, D27) | The packages as they are on main, which counts as stable: only finished versions (D25) |
| GitHub tags | `name@version` | Tested versions: git tags `<package>-v<version>` (D2) |
| `--ref=<branch or tag>` | all but `update` | Everything from that branch or tag, e.g. `main`, or a work branch to test several changed packages together |
| `--from=<folder>` | `install`, `search`, `pack` | A folder with one folder per package, like `packages/` here, or a disk written by `pk pack` |
| this computer | `pack` (default) | What is installed here; works offline |

For main, pk reads each package's `package.cfg` directly
(`raw.githubusercontent.com`), with no API request; GitHub may serve
the old state for up to 5 minutes after a merge (`Cache-Control:
max-age=300`, seen from a PC). `name@version` takes that tagged
version; for the tags, pk asks GitHub's API (`git/matching-refs/tags/`)
once per command. Without login GitHub allows 60 such requests per
hour and IP; on a server all computers share one. `search` lists the
packages on main with one API request.

## install

- Without a version, each package and its dependencies (`depends` in
  `package.cfg`, D15) come from main (D27).
- With `name@version`, that package comes from its tag; each dependency
  from its newest tag that fits the version asked for (D16):
  `counter@0.1.0` needing `ui 0.1.0` gets `ui 0.1.3` if that is tagged.
  Without a fitting tag, from where the package that needs it came
  from, with a warning.
- Missing dependencies are installed first, recursively. An installed
  dependency that is older than asked for is replaced; one that is newer
  than fits stays, with a warning, as going back could break the
  packages that wanted it newer.
- Packages named on the command line are installed again, even if they
  are installed already; existing files are overwritten.

## update

- Installs the version on main (D27) of every installed package, or of
  those named, if it is newer and compatible (D16): `ui 0.1.0` to
  `0.1.3`, not to `0.2.0`. Shows the list and asks first; `--yes` does
  not ask.
- A newer version that is not compatible is only shown; install it on
  purpose with `pk install ui`.
- Dependencies that the new versions need newer come along. pk itself
  comes last; it can replace its own file while it runs, as OpenOS
  reads a program whole before running it (read in OpenOS 1.8.9,
  `boot/00_base.lua`).
- `--stable`: see [Development versions](#development-versions).

## uninstall

- Deletes the files of the package and the folders below `/usr/lib/pk`,
  `/usr/share/pk` and `/etc/pk` that become empty. Shared folders like
  `/usr/bin` stay.
- Refuses if another installed package depends on it; `--force`
  removes it anyway.
- `--deps` also offers the packages that came only as a dependency and
  that nothing needs any more, in a checkbox menu (Up/Down, Space,
  Enter, Q). Unchecked ones stay and count as installed on purpose from
  then on. `--yes` removes without asking.

## search

- `pk search` lists all packages on main, with
  version, installed version in brackets and description.
  `pk search <text>` only those whose name or description contains the
  text.
- `--ref=<branch>` lists the packages on another branch instead, also untested
  ones (GitHub API `contents/packages`); `--from` those in a folder or
  on a disk.

## list and check

- `pk list` shows the installed packages and their versions: `(auto)`
  for those that came only as a dependency, `(dev)` for development
  versions, and newer versions as known from the last time pk asked
  GitHub (`/etc/pk/latest.cfg`).
- `install`, `search` and `update` ask GitHub anyway; after them pk says
  which packages can be updated.
- `pk check` says it on request. `pk check --on` adds the line
  `pk check --quiet` to `/home/.shrc`, which OpenOS runs at every shell
  start (read in OpenOS 1.8.9, `/etc/profile.lua`); `--off` removes it.
  `/home/.shrc` is the user's file, so pk only changes it on request.
- `--quiet` asks GitHub only once per boot (a mark in `/tmp`, which is
  empty after each boot) and says nothing if nothing can be updated or
  GitHub cannot be reached.

## pack: packages on a disk

`pk pack <target> <package>...` writes packages with all their
dependencies to a folder, usually a disk, laid out as they are
installed:

```text
/mnt/abc/usr/lib/pk/ui/ui.lua
/mnt/abc/usr/bin/counter.lua
/mnt/abc/etc/pk/installed/ui.cfg
/mnt/abc/etc/pk/installed/counter.cfg
```

By default it takes the packages from this computer, so they must be
installed; see [Where packages come from](#where-packages-come-from).
pk, ui and counter take about 135 KB.

### Two kinds of disk

On another computer, insert the disk and type `install` (OpenOS).

| | `pk pack /mnt/abc counter` | `pk pack --installer /mnt/abc counter` |
|---|---|---|
| `install` does | OpenOS copies the disk as it is | OpenOS runs pk from the disk |
| pk needed there | no | no |
| newer installed versions | overwritten | kept |
| choose what to install | no, all | yes, in a checkbox menu |

With the installer, a disk with several packages shows a checkbox menu
of the packages named when packing; their dependencies come along as
needed. Packages installed in the same or a newer version are not
picked to begin with. `pk install --from=/mnt/abc` does the same;
`--yes` installs without the menu.

### pk itself on the disk

pk is installed only if someone picks it:

- Packed by name (`pk pack --installer /mnt/abc pk counter`), it is
  picked in the menu to begin with.
- With `--installer` alone, it is still on the disk as
  `(optional: the package manager)`, but not picked: from outside one
  cannot see that the disk holds it.

The offered pk comes from the same source as the packages; `pack`
prints which pk it puts on the disk and where it came from.

### How the installer works

The installer is a `.install` file on the disk: OpenOS `install` runs
it instead of copying (read in OpenOS 1.8.9,
`lib/core/install_basics.lua`). It starts `.pk/pk.lua` from the disk
with `install --from=<disk>`. That pk is the one packed on the disk, or
else the one that packed it; its version is in `.pk/version`. If the
computer has a newer pk installed, the disk's pk hands the work over to
it, so the newest pk at hand always installs.

### What is on the disk already

| On the disk | `pack` |
|---|---|
| nothing | packs |
| only an earlier pack | asks, then adds: packages of the same name are replaced (their old files removed), others stay; an installer on it is renewed |
| other files | refuses, as OpenOS `install` would copy them too |

An earlier pack is recognised by `etc/pk/installed/`: every file must
be listed there, or be `.install`, `.pk/pk.lua` or `.pk/version`.
`--yes` adds without asking. `--clean` erases the disk first, after
asking (`[y/N]`), and only whole disks, not folders.

### Label

If the target is a whole disk, `pack` labels it, from the first package
other than pk, counting all packages named on the disk. It tries these
in order and keeps the first that the disk takes whole (it reads the
label back), so it needs not know how long a label may be:

| one package | several |
|---|---|
| `PKsystems counter 0.1.0` | `PKsystems counter +2` |
| `PKsystems counter` | `PK counter +2` |
| `PK counter 0.1.0` | `PK counter` |
| `PK counter` | |

`--label=<text>` sets that text instead. OpenOS `install` shows the
label when it asks, and `install <label>` picks that disk (read in
OpenOS 1.8.9, `lib/core/install_basics.lua`).

## Services

A package file `/etc/rc.d/<name>.lua` is an OpenOS rc service: it can
start at every boot (read in OpenOS 1.8.9, `bin/rc.lua`).

- pk **never turns a service on.** One package may serve clients and
  servers alike, so after installing pk only says how:
  `rc <name> enable; rc <name> start`, or the package's own command
  (e.g. `auth-server on`), or offers the package's setup (below).
- **Before removing a service file** (uninstall, or an update whose new
  version no longer has it), pk stops the service and turns it off
  (`rc <name> disable`). Otherwise OpenOS would report at every boot
  that the file is missing.
- **After updating a service that is on**, pk asks for a reboot:
  OpenOS's `rc` and `require` keep the old code until then, so a
  restart alone would run the old version.
- `rc <name> enable` and `disable` rewrite `/etc/rc.cfg`; comments in
  it are lost (OpenOS behaviour).

## Setup

A package may name a setup command in its `package.cfg`:

```lua
setup = { command = "dns server",
          text = "find the dns server and trust it (this computer does not become one)" },
```

After installing such a package **for the first time**, pk offers it:

```
Set up dns: find the dns server and trust it (this computer does not become one)? (runs: dns server) [Y/n]
```

- pk runs the command as if typed, and only after asking. It runs no
  other code of a package.
- Packages named on the command line come first, then dependencies:
  `pk install dns-server` makes this computer a dns server before dns
  looks for one.
- With `--yes`, or when a library that a program already loaded was
  replaced (it stays old until reboot), pk only says the command.

## Development versions

On a work branch, `package.cfg` holds the planned next version, e.g.
`0.1.3` (D25). pk records a package installed from a work branch
(`--ref=<branch>`, neither main nor a tag) as `0.1.3-dev` and keeps the
branch: `pk list` shows `dns 0.1.3-dev (dev, dns-new)`. Such versions
are not tested: `install`, `update` and `pack` warn about them. Which
commit of the branch it is does not show; install from the branch
again for its newest state. With `--from`, pk cannot tell where a
folder came from and records the version as it is.

`pk update --stable` replaces every installed development version with
the version on main (D27): `0.1.3-dev` becomes `0.1.3` once that is
merged, or goes back to e.g. `0.1.2` before. A package not on main
stays, with a warning. The plain `pk update` moves from `0.1.3-dev` to
`0.1.3` anyway once that is on main, as a version with a suffix comes
before the one without.

## What is installed

`/etc/pk/installed/<name>.cfg` per package: version, description,
depends, the files it wrote, `auto = true` if it came only as a
dependency, and `ref`, the work branch, for a development version. One file per package, so that copying a packed disk adds
entries without overwriting others.

Installed files of pk: `pk.lua` to `/usr/bin/pk.lua`, `man/pk` to
`/usr/man/pk`.
