# reactor

Regulates a passively cooled reactor of the mod Extreme Reactors
(1.12.2-0.4.5.68): the control rods go in as far as the energy buffer
is full. The reactor then makes about as much as the machines take, and
no fuel is burned for a full buffer.

Version 0.1.0. Needs OpenOS and a computer connected to the Reactor
Computer Port. In game: `man reactor`.

## Use

```sh
pk install reactor
reactor on               # start reactord, now and at every boot
reactor                  # status
reactor manual 30        # rods at 30 %, until ...
reactor auto             # ... they follow the buffer again
reactor off              # stop; the rods stay where they are
reactor on --sim         # regulate a simulated reactor (tests)
reactor sim 1500         # its machines now take 1500 RF/t
```

With several reactors: `reactor on --address=ADDRESS`. Reactors with
turbines (actively cooled) are not supported yet.

## How it works

- The rc service `reactord` measures and sets the rods once a second.
- In auto mode the rods are as many percent in as the buffer is full.
  The buffer settles where production meets use.
- In manual mode the rods stay at the level given.
- *Used* in the status is computed: production minus what stayed in the
  buffer. With a full buffer it shows what is produced, as the surplus
  is lost.

## The mod

Read in the ExtremeReactors 1.12.2-0.4.5.68 jar (with ZeroCore
1.12.2-0.1.2.9), not yet tested in game:

- The port is the component `br_reactor`; all its calls are direct.
- The buffer holds 10,000,000 RF, whatever the size of the reactor.
- While active the reactor burns fuel even when the buffer is full; the
  surplus is lost.
- Rod levels outside 0-100 raise an error; rod indices start at 0, in
  no fixed order.
- Heat does no harm: there is no explosion or meltdown in the mod. Hot
  fuel only makes less radiation, so less energy from the same fuel.
  That is why there is no temperature limit.
- An actively cooled reactor does not fill its energy buffer; turbines
  make the energy (`br_turbine`).

## For programs

```lua
local reactor = require("pk.reactor")
local c = reactor.running     -- the controller of reactord, or nil
c.status                      -- stored, capacity, rods, produced, used, ...
c:setMode("manual", 30)
local sim = require("pk.reactor.sim").new()   -- the calls of br_reactor
```

The library never prints or asks anything.

Tests: `python tools/net/net.py reactor` (needs lupa). Not yet tested
in Ocelot or in game.

## Files

| Path | What |
|---|---|
| `/etc/pk/reactor.cfg` | settings: `mode`, `level`, `address`, `sim`, `interval` |
| `/etc/rc.d/reactord.lua` | the rc service |
