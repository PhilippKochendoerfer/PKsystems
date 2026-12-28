# pk

The package manager of PKsystems: installs, updates, removes, finds and
packs packages of this repository on an OpenComputers machine (#11).

Version 0.1.0 (on work branches `0.1.0-dev.<n>`, D25). Needs OpenOS; an internet card for GitHub.

## First install

`pk` installs itself. Download it once to a folder that exists, then
let it install itself properly:

```
wget -f https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/main/packages/pk/pk.lua /tmp/pk.lua
/tmp/pk.lua install pk
```

This takes the newest tagged pk. As long as pk has no tag yet, use
`/tmp/pk.lua install --ref=main pk`.

Or from a disk that `pk pack` wrote with pk on it: type `install`.

## Use

```
pk install ui-examples            # also installs ui, which it needs
pk install counter@0.1.0          # an older version
pk install --ref=main counter     # not tested yet: as on main
pk install --from=/home/packages counter
pk update                         # newest compatible versions
pk update --stable                # development versions back to tested ones
pk search ui                      # find packages
pk uninstall --deps ui-examples   # and ui, if nothing else needs it
pk pack /mnt/abc counter          # counter and ui onto a disk
pk list
pk check --on                     # notice of updates at shell start
```

### install

- By default from GitHub, only tested versions: the git tags
  `<package>-v<version>`. `counter@0.1.0` takes that version, `counter`
  the newest tag.
- Each dependency comes from its newest tag that fits the version asked
  for (D16): `counter 0.1.0` needing `ui 0.1.0` gets `ui 0.1.3` if that
  is tagged. Without a fitting tag, from where the package that needs
  it came from, with a warning.
- The tags are asked from GitHub's API (`git/matching-refs/tags/`), all
  in one request per command. Without login GitHub allows 60 such requests per hour and IP; on a
  server all computers share one.
- `--ref=<branch or tag>` takes everything from there instead, e.g.
  `--ref=main`, or a work branch to test several changed packages
  together.
- Dependencies (`depends` in `package.cfg`, D15) are installed first,
  recursively, if missing. An installed dependency that is older than
  asked for (D16) is replaced; one that is newer than fits stays, with a
  warning, as going back could break the packages that wanted it newer.
- Packages named on the command line are installed again, even if they
  are installed already; existing files are overwritten.
- After installing a library, `reboot`: `require` keeps loaded
  libraries until then.

### update

- Installs the newest compatible tag (D16) of every installed package,
  or of those named: `ui 0.1.0` to `0.1.3`, not to `0.2.0`. Shows the
  list and asks first; `--yes` does not ask.
- A newer version that is not compatible is only shown; install it on
  purpose with `pk install ui@0.2.0`.
- Dependencies that the new versions need newer come along. pk itself
  comes last; it can replace its own file while it runs, as OpenOS
  reads a program whole before running it (read in OpenOS 1.8.9,
  `boot/00_base.lua`).

### Development versions

Work branches carry versions like `0.1.3-dev.2` (D25), e.g. with
`--ref=<branch>`. They are not tested: `install`, `update` and `pack`
warn about them, and `pk list` marks them `(dev)`.

`pk update --stable` replaces every installed development version with
the newest tag of its line (D16): `0.1.3-dev.2` becomes `0.1.3` if that
is tagged, else the newest before it, e.g. `0.1.2`. Without a tag in
that line, the package stays, with a warning. The plain `pk update`
moves from `0.1.3-dev.2` to `0.1.3` anyway once that is tagged, as a
version with a suffix comes before the one without.

### search

- `pk search` lists all tested packages (those with a tag), with
  version, installed version in brackets and description.
  `pk search <text>` only those whose name or description contains the
  text.
- `--ref=main` lists the packages on a branch instead, also untested
  ones (GitHub API `contents/packages`); `--from` those in a folder or
  on a disk.

### Notice of updates

- `install`, `search` and `update` ask GitHub for the tags anyway; after
  them pk says which packages can be updated. `pk list` shows newer
  versions as known from then (`/etc/pk/latest.cfg`).
- `pk check` says it on request. `pk check --on` adds the line
  `pk check --quiet` to `/home/.shrc`, which OpenOS runs at every shell
  start (read in OpenOS 1.8.9, `/etc/profile.lua`); `--off` removes it.
  `/home/.shrc` is the user's file, so pk only changes it on request.
- `--quiet` asks GitHub only once per boot (a mark in `/tmp`, which is
  empty after each boot) and says nothing if nothing can be updated or
  GitHub cannot be reached.

### uninstall

- Deletes the files of the package and the folders below `/usr/lib/pk`,
  `/usr/share/pk` and `/etc/pk` that become empty. Shared folders like
  `/usr/bin` stay.
- Refuses if another installed package depends on it; `--force`
  removes it anyway.
- `--deps` also offers the packages that came only as a dependency and
  that nothing needs any more, in a checkbox menu. Unchecked ones stay
  and count as installed on purpose from then on. `--yes` removes
  without asking.

### pack

Writes packages with all their dependencies to a folder, usually a
disk, laid out as they are installed:

```
/mnt/abc/usr/lib/pk/ui/ui.lua
/mnt/abc/usr/bin/counter.lua
/mnt/abc/etc/pk/installed/ui.cfg
/mnt/abc/etc/pk/installed/counter.cfg
```

On another computer, insert the disk and type `install` (OpenOS). pk,
ui and counter take about 135 KB. Two kinds of disk:

| | `pk pack /mnt/abc counter` | `pk pack --installer /mnt/abc counter` |
|---|---|---|
| `install` does | OpenOS copies the disk as it is | OpenOS runs pk from the disk |
| pk needed there | no | no |
| newer installed versions | overwritten | kept |
| choose what to install | no, all | yes, in a checkbox menu |

With the installer, a disk with several packages shows a checkbox menu
of the packages named when packing; their dependencies come along as
needed. Packages installed in the same or a newer version are not
picked to begin with. The same happens with
`pk install --from=/mnt/abc`; `--yes` installs without the menu.

What is on the disk already:

| On the disk | `pack` |
|---|---|
| nothing | packs |
| only an earlier pack | asks, then adds: packages of the same name are replaced (their old files removed), others stay; an installer on it is renewed |
| other files | refuses, as OpenOS `install` would copy them too; `--clean` erases the disk first, after asking (`[y/N]`), and only whole disks, not folders |

An earlier pack is recognised by `etc/pk/installed/`: every file must
be listed there, or be `.install` or `.pk/pk.lua`. `--yes` adds without
asking.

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

`--label=<text>` sets that text instead.
OpenOS `install` shows the label when it asks, and `install <label>`
picks that disk (read in OpenOS 1.8.9, `lib/core/install_basics.lua`).

pk itself is installed only if someone picks it. Packed by name
(`pk pack --installer /mnt/abc pk counter`), it is picked in the menu
to begin with. With `--installer` alone it is still on the disk, as
`(optional: the package manager)`, but not picked: from outside one
cannot see that the disk holds it. The offered pk comes from the same
source as the packages: this computer, GitHub tags (`--github`), a
branch (`--ref`) or a folder (`--from`); `pack` prints which pk it puts
on the disk and where it came from.

By default `pack` takes the packages from this computer, so they must
be installed. `--github` (or a `name@version`) takes them from GitHub
tags as `install` does; `--ref` or `--from` as for `install`.

The installer is a `.install` file on the disk: OpenOS `install` runs
it instead of copying (read in OpenOS 1.8.9,
`lib/core/install_basics.lua`). It starts `.pk/pk.lua` from the disk
with `install --from=<disk>`. That pk is the one packed on the disk, or
else the one that packed it; its version is in `.pk/version`. If the
computer has a newer pk installed, the disk's pk hands the work over to
it, so the newest pk at hand always installs.

## What is installed

`/etc/pk/installed/<name>.cfg` per package: version, description,
depends, the files it wrote, and `auto = true` if it came only as a
dependency (`pk list` shows `(auto)`). One file per package, so that
copying a packed disk adds entries without overwriting others.

Installed files: `pk.lua` to `/usr/bin/pk.lua`, `man/pk` to
`/usr/man/pk`.
