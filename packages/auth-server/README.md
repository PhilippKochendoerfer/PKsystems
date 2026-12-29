# auth-server

The auth server of PKsystems accounts ("the office", #44): keeps the
accounts and which computer belongs to which account. Players use the
package [auth](../auth/) (`auth new`, `login`, ...); services such as
dns ask this server who sent a message.

Version 0.1.1 (in development). Needs OpenOS and a network card; pk
also installs auth and net. In game: `man auth-server`.

> **Not security.** Accounts prevent mistakes; they do not stop a player
> who wants to get around them (D6). As the admin you can read and
> change everything. Passwords arrive in clear and are stored as
> SHA-256 with a salt: players must **never use a real password**.

## Use

On the computer that is to be the office:

```sh
pk install auth-server
auth-server on              # now and at every boot (rc authd)
auth-server on --name=amt   # the same, with a name (default pksystems)
auth-server status
auth-server list
auth-server remove ACCOUNT
auth-server reset ACCOUNT   # a new password, e.g. when forgotten
auth-server off
```

The name only matters when several auth servers answer: then clients
choose one with `--at=NAME`. Later, with dns, a server's name will be
its dns name.

`pk uninstall auth-server` stops the service and takes it out of boot
first (pk 0.1.1).

## How it works

- `/etc/rc.d/authd.lua` is an OpenOS rc service around the server logic
  `pk.auth.server`; `auth-server on` runs `rc authd enable` and
  `rc authd start` (read in OpenOS 1.8.9, `bin/rc.lua`).
- The logic has no network, files or clock inside, so it is tested on
  the PC, and the library on this computer asks it directly.
- Accounts: Minecraft name, password as SHA-256 of a 16 byte salt and
  the password (data card if there is one, else Lua), trusted
  addresses, short logins in memory only.
- Accounts can be created from any computer, relying on honesty;
  `create = "onsite"` in `/etc/pk/auth.cfg` allows them only with
  `auth new` typed on this computer.
- Requests are handled one after another, each in a moment; the slowest
  part is sending the answer. Signals wait in a queue of 256 (read in
  OpenComputers master-MC1.12, `application.conf` `maxSignalQueueSize`).
  The service only runs while some program waits for input or signals,
  so **run nothing heavy on the auth server**: the shell waiting at its
  prompt is fine.

Tested on the PC (`python tools/net/net.py auth-server`); not yet in
Ocelot or in game. To test in Ocelot: `auth-server on` in the shell,
then a program that loads OpenOS's `thread` library; authd should still
answer (read in OpenOS 1.8.9, `lib/process.lua`, not tried).

## Files

| Path | What |
|---|---|
| `/etc/pk/auth.cfg` | settings: `name`, `create` |
| `/etc/pk/auth/accounts.cfg` | the accounts |
| `/etc/rc.d/authd.lua` | the rc service |
