# pk

The package manager of PKsystems: installs, removes and packs packages
of this repository on an OpenComputers machine (#11).

Version 0.1.0. Needs OpenOS; an internet card for GitHub.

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
pk uninstall --deps ui-examples   # and ui, if nothing else needs it
pk pack /mnt/abc counter          # counter and ui onto a disk
pk list
```

### install

- By default from GitHub, only tested versions: the git tags
  `<package>-v<version>`. `counter@0.1.0` takes that version, `counter`
  the newest tag.
- Each dependency comes from its newest tag that fits the version asked
  for (D16): `counter 0.1.0` needing `ui 0.1.0` gets `ui 0.1.3` if that
  is tagged. Without a fitting tag, from where the package that needs
  it came from, with a warning.
- The tags are asked from GitHub's API
  (`git/matching-refs/tags/<package>-v`), once per package and run.
  Without login GitHub allows 60 such requests per hour and IP; on a
  server all computers share one.
- `--ref=<branch or tag>` takes everything from there instead, e.g.
  `--ref=main`, or a work branch to test several changed packages
  together.
- Dependencies (`depends` in `package.cfg`, D15) are installed first,
  recursively, if missing. An installed dependency is kept, even if its
  version is not the one asked for (D16); that only gives a warning.
- Packages named on the command line are installed again, even if they
  are installed already; existing files are overwritten.
- After installing a library, `reboot`: `require` keeps loaded
  libraries until then.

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

On another computer, insert the disk and type `install` (OpenOS). Two
kinds of disk:

| | `pk pack /mnt/abc counter` | `pk pack --installer /mnt/abc counter` |
|---|---|---|
| `install` does | OpenOS copies the disk as it is | OpenOS runs pk from the disk |
| pk needed there | no | no |
| newer installed versions | overwritten | kept |

pk itself is installed only if it is packed too:
`pk pack --installer /mnt/abc pk counter`.

By default `pack` takes the packages from this computer, so they must
be installed. `--github` (or a `name@version`) takes them from GitHub
tags as `install` does; `--ref` or `--from` as for `install`.

The installer is a `.install` file on the disk: OpenOS `install` runs
it instead of copying (read in OpenOS 1.8.9,
`lib/core/install_basics.lua`). It starts `.pk/pk.lua` from the disk
with `install --from=<disk>`.

## What is installed

`/etc/pk/installed/<name>.cfg` per package: version, description,
depends, the files it wrote, and `auto = true` if it came only as a
dependency (`pk list` shows `(auto)`). One file per package, so that
copying a packed disk adds entries without overwriting others.

Installed files: `pk.lua` to `/usr/bin/pk.lua`, `man/pk` to
`/usr/man/pk`.
