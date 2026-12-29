# auth

Accounts for PKsystems: one login for all services (#44). An auth
server knows which computer belongs to which account; services such as
dns ask it who sent a message.

Version 0.1.1 (in development). Needs OpenOS, a network card and the
package [net](../net/); on the server's own computer it works without a
network card. In game: `man auth`.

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

On every computer (pk also installs net):

```sh
pk install auth
auth new           # create your account: a password (4+ characters), twice
login              # asks: stay logged in on this computer? [Y/n]
whoami             #   yes: until logout; no: 5 minutes (shared computers)
login --once       # or --stay: answer the question in advance
logout
passwd
```

The auth server itself is the package [auth-server](../auth-server/):
`pk install auth-server` and `auth-server on` on the computer that is
to be the office.

Every command shows which auth server it uses. When several answer,
choose one with `--at=NAME`, e.g. `login --at=basis2`.

The account name is your Minecraft name, taken from the Enter key you
press (`auth new NAME` and `login NAME` if the server does not pass
player names on).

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
- Finding the server (package net): a client sends a broadcast on
  port 54 and takes the only server that answers. With several, choose
  with `--at=NAME`, or set `realm` or `server` in `/etc/pk/auth.cfg`
  (D26).
- When the auth server runs on the same computer, the library asks it
  directly, without the network.

Tested on the PC (`python tools/net/net.py auth`, with the server logic
of auth-server); not yet in Ocelot or in game.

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
| `/etc/pk/auth.cfg` | settings: `server` (an address), `realm` (a server name) |

## For programs

```lua
local auth = require("pk.auth")
local name, reason = auth.who(address)   -- whose computer sent this?
local me = auth.whoami()
auth.whoAsync(address, nil, function(name, server) end) -- without waiting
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
