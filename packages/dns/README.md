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
dns list                         # your names (needs a login)
dns list bob                     # the names of bob
dns server                       # which dns server is used
dns trust                        # the dns servers this computer trusts
dns trust dns.pk ADDRESS         # trust one, e.g. from your admin's sign
dns trust --remove dns.pk
```

## Trusting the dns server

The dns server vouches for every other address, so it must be the real
one. The sender address of a message cannot be faked (read in
OpenComputers master-MC1.12, `server/component/NetworkCard.scala`):
once this computer knows the right address, nothing can pose as the
server. Only the first contact is open, as anyone can run a server of
the same name.

So the first `dns` command shows the server's full address and asks
whether to trust it: compare it with the address your admin shows. The
address is kept in `/etc/pk/dns.cfg`. If the name later answers from
another address, `dns` refuses with a warning; a trusted server is
used even when a fake of the same name answers too. Programs get
`nil, "untrusted", {server}` and can ask their player, then call
`dns.trust(name, address)`.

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
- Only a **domain** (the last part: `amt` of `shop.amt`) has an owner:
  the account that registered it first.
- Every **subdomain** (`shop.amt`, `kasse.shop.amt`) belongs to the
  owner of its domain; only that owner may add, change or remove them.
- Registering a subdomain of a free domain takes the domain too, without
  an address: `dns lookup amt` then says the domain is taken but has no
  address yet. Steps in between (`shop.amt`) need not exist.
- Removing a domain removes every name below it.
- No names are reserved: whoever runs the dns server takes `pk` first,
  e.g. `dns-server on --name=dns.pk --owner=alice`.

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
| `/etc/pk/dns.cfg` | settings: `server` (an address), `realm` (a server name), `trusted` (name -> address) |
