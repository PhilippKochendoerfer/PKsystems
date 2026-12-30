# PKsystems

Graphical programs and a package manager for
[OpenComputers](https://github.com/MightyPirates/OpenComputers) 1.8.8 on
Minecraft 1.12.2, running on OpenOS. Named after a fictional company.

![ui-website, an example program built with the ui library](packages/ui-examples/docs/website.png)

## Quick start

On an OpenComputers computer with OpenOS and an internet card:

```sh
wget -f https://raw.githubusercontent.com/PhilippKochendoerfer/PKsystems/main/packages/pk/pk.lua /tmp/pk.lua
/tmp/pk.lua install pk
pk install counter
counter
```

The first two lines install `pk`, the package manager. `pk` then
installs `counter` and the `ui` library it needs. Without an internet
card, packages come on a disk: insert it and type `install`.

## Packages

| Package | What it is |
|---|---|
| [pk](packages/pk/README.md) | The package manager: install, update, remove, search, pack onto disks |
| [ui](packages/ui/README.md) | Library for graphical programs: layouts, text, buttons, themes |
| [counter](packages/counter/README.md) | The smallest program for `ui`, a "hello world" |
| [ui-examples](packages/ui-examples/README.md) | Example programs that show what `ui` can do |
| [net](packages/net/README.md) | Library, the base of network services: finding a server, requests and answers |
| [auth](packages/auth/README.md) | Accounts, for every computer: `auth new`, `login`, `logout`, `whoami`, `passwd` |
| [auth-server](packages/auth-server/README.md) | The auth server that keeps the accounts |
| [dns](packages/dns/README.md) | Names for network cards: `dns lookup`, `dns register` |
| [dns-server](packages/dns-server/README.md) | The dns server that keeps the names |
| [reactor](packages/reactor/README.md) | Regulates an Extreme Reactors reactor: keeps its energy buffer at a target |
| [reactor-ui](packages/reactor-ui/README.md) | The reactor regulation on the screen |

`pk search` lists them in game. In game, `man <program>` explains a
program, e.g. `man pk`.

By default pk installs the packages as they are on main, which counts
as stable (D27). Tested states also carry a git tag
`<package>-v<version>`, e.g. to go back: `pk install counter@0.1.0`.

## For developers

- [docs/decisions.md](docs/decisions.md): what currently applies, e.g.
  the package format and where files go.
- [docs/opencomputers-costs.md](docs/opencomputers-costs.md): what
  drawing costs on the GPU.
- Ideas and open questions are
  [issues](https://github.com/PhilippKochendoerfer/PKsystems/issues)
  labeled `idea` or `question`.
- Each package lives in its own folder under [packages/](packages/),
  with a `package.cfg`, a README and, for programs, a man page.
- [tools/render](tools/render/README.md) makes the pictures in the
  documentation from the programs themselves.
