# pk

The package manager of PKsystems: installs packages of this repository
on an OpenComputers machine. Stage 1 of #11: install with dependencies,
from GitHub (a branch or tag) or from a local folder, and remember what
is installed. Replacing too old dependencies and uninstalling come with
stage 2.

Version 0.1.0. Needs OpenOS; an internet card for GitHub.

## First install

`pk` installs itself. Download it once to a folder that exists, then
let it install itself properly:

```
wget -f https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/main/packages/pk/pk.lua /tmp/pk.lua
/tmp/pk.lua install pk
```

## Use

```
pk install ui-examples            # also installs ui, which it needs
pk install --ref=ui-v0.1.0 ui     # a tagged version
pk install --from=/mnt/abc/packages counter
pk list
```

- Dependencies (`depends` in `package.cfg`, D15) are installed first,
  recursively, if missing. An installed dependency of another version
  than asked for (D16) gives a warning and is kept.
- Packages named on the command line are installed again, even if they
  are installed already; existing files are overwritten.
- `/etc/pk/installed.cfg` keeps per package its version and the files it
  wrote.
- After installing a library, `reboot`: `require` keeps loaded
  libraries until then.

Installed files: `pk.lua` to `/usr/bin/pk.lua`, `man/pk` to
`/usr/man/pk`.
