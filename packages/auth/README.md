# auth

Accounts for PKsystems: one login for all services (#44). An auth
server knows which computer belongs to which account; services such as
dns ask it who sent a message.

Version 0.1.0 (in development). Needs OpenOS and a network card; the
server and a client on the same computer also work without one. In
game: `man auth`.

> **Not security.** Accounts make services easier to use and prevent
> mistakes; they do not stop a player who wants to get around them
> (D6). **Accounts rely on honesty:** anyone can create one with any
> name. The admin of the auth server can read and change everything.
> **Never use a real password**, one you use anywhere outside this game.

- [Use](#use)
- [How it works](#how-it-works)
- [Access](#access)
- [Files](#files)
- [For programs](#for-programs)
- [Not yet](#not-yet)

## Use

On the computer that is to be the auth server:

```sh
pk install auth
auth serve on      # starts it now and at every boot
auth serve on --name=amt   # the same, with a name (default pksystems)
```

The name only matters when several auth servers answer: then clients
choose one with `--at=NAME`. Later, with dns, a server's name will be
its dns name.

On every computer:

```sh
pk install auth
auth new           # create your account: a password, twice
login              # asks: stay logged in on this computer? [Y/n]
whoami             #   yes: until logout; no: 5 minutes (shared computers)
login --once       # or --stay: answer the question in advance
logout
passwd
```

Every command shows which auth server it uses. When several answer,
choose one with `--at=NAME`, e.g. `login --at=basis2`.

The account name is your Minecraft name, taken from the Enter key you
press (`auth new NAME` and `login NAME` if the server does not pass
player names on).

Before `pk uninstall auth` on the server, type `auth serve off`;
otherwise OpenOS reports at every boot that `/etc/rc.d/authd.lua` is
missing.

## How it works

- The sender address of a network message is the address of the
  sending card, set by the game; programs cannot choose it (read in
  OpenComputers master-MC1.12, `server/component/NetworkCard.scala`).
  So the auth server keeps which address belongs to which account, and
  a service asks it "who is address X?".
- `login` adds this computer's address to the account; an address
  belongs to one account. A short login (`--once`) covers a permanent
  one for its 5 minutes only: Bob at Alice's computer, then it is
  Alice's again. `logout` ends the short one first.
- The server finds itself: a client sends a broadcast on port 54 and
  takes the only server that answers. With several, set `realm` or
  `server` in `/etc/pk/auth.cfg` (D26).
- When the auth server runs on the same computer, the library asks it
  directly, without the network.
- The server is an OpenOS rc service, `/etc/rc.d/authd.lua`;
  `auth serve on` runs `rc authd enable` and `rc authd start`.

- Requests are handled one after another, each in a moment; the
  slowest part is sending the answer. Signals wait in a queue of 256
  (read in OpenComputers master-MC1.12, `application.conf`
  `maxSignalQueueSize`). The service only runs while some program waits
  for input or signals, so **run nothing heavy on the auth server**: the
  shell waiting at its prompt is fine.

Tested on the PC (server logic and library, `python tools/net/net.py
auth`); not yet in Ocelot or in game. To test in Ocelot: `auth serve on`
in the shell, then a program that loads OpenOS's `thread` library; authd
should still answer (read in OpenOS 1.8.9, `lib/process.lua`, not tried).

## Access

What each part does, honestly:

| | does | does not |
|---|---|---|
| account name | the Minecraft name from the Enter key | prove anything: a program can fake key presses (`computer.pushSignal`) |
| password | sent once to the server, directly (other cards do not see it); stored as SHA-256 with a salt | resist an admin or a weak password |
| login | makes this computer count as you | tell programs apart: every program on it counts as you |

## Files

| Path | What |
|---|---|
| `/etc/pk/auth.cfg` | settings: `server`, `realm` (client); `name`, `create` (server) |
| `/etc/pk/auth/accounts.cfg` | the accounts, on the server |

## For programs

```lua
local auth = require("pk.auth")
local name, reason = auth.who(address)   -- whose computer sent this?
local me = auth.whoami()
```

Every function takes the server name `at` last (`nil`: the default
one) and returns the server that answered second, e.g.
`auth.login(name, password, true, "basis2")`. The library never asks or
prints anything, so it works in programs without a shell; with several
servers and no `at` it returns `nil, "several", servers`.

Errors are `nil` and a reason (`"noserver"`, `"timeout"`, `"unknown"`,
...); `auth.explain(reason)` gives a text. Answers of `who` are kept
for 30 seconds.

## Not yet

Accounts only on site, a kiosk, a warning about a fake server (#45),
cards and passkeys (#43): see #44.
