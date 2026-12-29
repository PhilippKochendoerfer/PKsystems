# dns-server

The dns server of PKsystems: keeps names and the card addresses they
belong to (#42). Players use the package [dns](../dns/) (`dns lookup`,
`dns register`, ...).

Version 0.1.0 (in development). Needs OpenOS and a network card; pk
also installs dns, auth and net. In game: `man dns-server`.

> **Not security.** Names prevent mistakes; they do not stop a player
> who wants to get around them (D6). As the admin you can read and
> change every name, and so can **anyone who gets to the server
> computer**: protect it in the game (a locked room, a protected area),
> not in software.

## Use

On the computer that is to be the dns server:

```sh
pk install dns-server
dns-server on                     # now and at every boot (rc dnsd)
dns-server on --name=amt          # with a name (default pksystems)
dns-server on --auth=pksystems    # the auth server it trusts
dns-server on --name=dns.pk --owner=alice
                                  # also enters dns.pk for this computer,
                                  # and pk owned by alice
dns-server status
dns-server list [ACCOUNT]
dns-server owner DOMAIN [ACCOUNT] # who owns a domain; a new one is held
                                  # without address
dns-server add NAME [ADDRESS] [--owner=ACCOUNT]   # no login, no rules;
                                  # --owner: the owner of NAME's domain
dns-server remove NAME
dns-server admin add ACCOUNT      # may change every name remotely
dns-server admin remove ACCOUNT
dns-server off
```

Setting up, e.g. with auth-server on the same computer:

```sh
auth-server on --name=auth.pk
dns-server on --name=dns.pk --auth=auth.pk --owner=alice
dns-server add auth.pk            # this computer's card; pk stays alice's
```

`on --name=NAME` enters NAME for this computer's card if it is free (or
held without address); its domain gets the owner of `--owner`. Names
belong to the owner of their domain (see [dns](../dns/)).

`add` works without auth, so it also works before the auth server
runs. `--owner` and `admin add` warn when the auth server does not know
the account, or does not answer, and go on: a typo is fixed by running
the command again.

Without `--auth` it trusts the only auth server that answers. With
several, set one: names then belong to accounts of that server.

**The network card needs two open ports**, 53 for dns and 54 for the
answers of the auth server: a wired card or a wireless card from tier 2
on. A tier 1 wireless card can open only one (read in OpenComputers
master-MC1.12, `application.conf` `maxOpenPorts`). When auth-server
runs on the same computer, port 53 is enough.

`pk uninstall dns-server` stops the service and takes it out of boot
first (pk 0.1.1).

## How it works

- `/etc/rc.d/dnsd.lua` is an OpenOS rc service around the server logic
  `pk.dns.server`; `dns-server on` runs `rc dnsd enable` and
  `rc dnsd start` (read in OpenOS 1.8.9, `bin/rc.lua`).
- The logic has no network, files or clock inside, so it is tested on
  the PC, and the library on this computer asks it directly.
- `register` and `remove`: the server asks its auth server who the
  sending computer belongs to, **without waiting** (`auth.whoAsync`),
  and answers when that answer comes. A service that waited would
  swallow the signals of the program that runs meanwhile, e.g. keys
  typed into the shell (read in OpenOS 1.8.9, `lib/event.lua`).
- Requests are handled one after another. The service only runs while
  some program waits for input or signals, so **run nothing heavy on
  the dns server**.

Tested on the PC (`python tools/net/net.py dns-server`); in Ocelot by
hand with auth-server on the same computer; not yet in game.

## Files

| Path | What |
|---|---|
| `/etc/pk/dns.cfg` | settings: `name`, `auth`, `admins` |
| `/etc/pk/dns/names.cfg` | the names |
| `/etc/rc.d/dnsd.lua` | the rc service |
