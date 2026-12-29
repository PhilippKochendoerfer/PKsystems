# dns

Names for network cards: `shop.amt` instead of
`3f2a9c1e-0b4d-4c7a-9e21-5d8f0a6b3c11` (#42). A dns server keeps which
name belongs to which card address; this package asks it, and gives
names to your computers.

Version 0.1.0 (in development). Needs OpenOS, a network card and the
packages [net](../net/) and [auth](../auth/). In game: `man dns`.

> **Not security.** Names prevent mistakes; they do not stop a player
> who wants to get around them (D6). The admin of the dns server can
> change every name.

## Use

```sh
pk install dns
dns lookup shop.amt              # the card address, and its owner
dns register shop.amt            # give the name to this computer
dns register shop.amt ADDRESS    # ... or to another card
dns remove shop.amt
dns server                       # which dns server is used
```

`register` and `remove` need this computer to be logged in at the auth
server the dns server trusts (package auth). If it is not, `dns` offers
to run `login` there. `lookup` needs no account.

When several dns servers answer, choose one with `--at=NAME`.

## Names

- Parts between dots, at most 3: `amt`, `shop.amt`, `kasse.shop.amt`.
- Each part: a-z, 0-9 and `-`, starts with a letter, does not end with
  `-`, at most 32 characters; the whole name at most 64. Stored in lower
  case.
- A name must not look like a card address.
- A name belongs to the account that registered it; only that account
  may change or remove it.
- A name below another one (`shop.amt` below `amt`) needs the one above
  to be free or yours.

## For programs

```lua
local dns = require("pk.dns")
local address = dns.resolve("shop.amt")   -- an address stays as it is
local address, server, owner = dns.lookup("shop.amt")
local name, why, authServer = dns.register("shop.amt")
```

Every function takes the dns server name `at` last (`nil`: the default
one). Errors are `nil` and a reason (`"unknown"`, `"denied"`,
`"taken"`, `"noserver"`, `"timeout"`, ...); `dns.explain(reason)` gives
a text. Answers of `lookup` are kept for 60 seconds. The library never
asks or prints anything.

## How it works

- Finding the server and the messages: package net, port 53.
- `register` and `remove`: the dns server asks its auth server who the
  sending computer belongs to. The sender address is set by the game
  (read in OpenComputers master-MC1.12,
  `server/component/NetworkCard.scala`).

Tested on the PC (`python tools/net/net.py dns`, with the server logic
of dns-server); not yet in game.

## Files

| Path | What |
|---|---|
| `/etc/pk/dns.cfg` | settings: `server` (an address), `realm` (a server name) |
