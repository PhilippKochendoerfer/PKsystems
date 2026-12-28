# net

The base of PKsystems network services such as auth and dns: one
message format, finding a server, sending a request and waiting for
its answer, and answering on every network card. A library only:
`require("pk.net")`.

Version 0.1.0 (in development). Needs OpenOS and a network card.

## Use

```lua
local net = require("pk.net")
local proto = net.protocol({ tag = "pkauth", version = 1, port = 54 })

-- client
local client = net.client(proto, { config = "/etc/pk/auth.cfg" })
local answer, server = client:request(nil, "who", address)

-- server, e.g. in an rc service
local service = net.serve(proto, function(from, msg, now)
  return { "ok", "..." }
end)
service:stop()
```

## How it works

- **Messages** are `tag, version, op, id, args...`: at most 4 args, as a
  packet has at most 8 parts; only nil, boolean, number and string
  (read in OpenComputers master-MC1.12, `application.conf`). `id` is a
  random number that matches an answer to its request.
- **One port per service**: a tier 1 wireless card can open only one
  (`maxOpenPorts`). The client opens it only while it waits, and closes
  it only if it opened it.
- **Who sent it** is the address of the sending card, set by the game;
  programs cannot choose it (`server/component/NetworkCard.scala`).
  Services build on that.
- **Finding a server** (D26): a server on this computer; else `server`
  (an address) in the service's settings file; else one found before;
  else a broadcast `where [name]`, waiting 2 seconds. With several
  answers and no name (`realm` in the settings, or `at`), it returns
  `nil, "several", servers` instead of picking one. Servers found are
  kept until reboot or until one does not answer.
- **Answering**: `net.serve` listens on every network card. The handler
  runs inside whichever program pulls signals (read in OpenOS 1.8.9,
  `lib/event.lua`), so it must not block; requests are handled one
  after another.
- Waiting for an answer uses `event.pull`, which drops other signals
  meanwhile: fine for commands, not for ui apps (a form with a callback
  is planned, #44).

Tested on the PC with an imitation of network cards (`python
tools/net/net.py net`); not yet in Ocelot or in game.

## Later

A form with a callback for ui apps; a safe first connection (#45).
