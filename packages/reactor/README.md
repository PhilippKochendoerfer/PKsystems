# reactor

Regulates a passively cooled reactor of the mod Extreme Reactors
(1.12.2-0.4.5.68): the control rods keep the energy buffer at a target,
50 % unless set. The reactor then makes as much as the machines take,
keeps a reserve, and burns no fuel for a full buffer.

Version 0.2.0. Needs OpenOS and a computer connected to the Reactor
Computer Port. In game: `man reactor`.

## Use

```sh
pk install reactor
reactor on               # start reactord, now and at every boot
reactor                  # status
reactor target 80        # keep the buffer at 80 %
reactor response 120     # calmer: make up a gap over 120 s (default 60)
reactor manual 30        # rods at 30 %, until ...
reactor auto             # ... they keep the buffer at the target again
reactor off              # stop; the rods stay where they are
reactor on --sim         # regulate a simulated reactor (tests)
reactor sim 1500         # its machines now take 1500 RF/t
```

With several reactors: `reactor on --address=ADDRESS`. Reactors with
turbines (actively cooled) are not supported yet.

## How it works

- The rc service `reactord` measures and sets the rods once a second.
- Auto mode wants the reactor to make what is used, plus what the
  buffer lacks spread over `response` seconds (default 60), and sets
  the rods for that at once. For this it learns how many RF/t each
  open rod percent makes, whenever production is steady. Until it
  knows, it opens the rods by 10 % and waits. Switching to auto starts
  from where the rods are, without a jump.
- With several rods the level has steps between whole percents, as
  many as there are rods (at most 10): some rods go one percent deeper
  than the others (`setControlRodLevel`; from knowledge, not
  read in the mod source; a port without it gets whole percents).
- In manual mode the rods stay at the level given.
- *Used* in the status is computed: production minus what stayed in the
  buffer. With a full buffer it is only an upper bound, as the surplus
  is lost; the status then says so.
- *Yield* is RF per mB of fuel, averaged over about a minute. A cooler
  reactor has a higher yield (see below).

In the simulated reactor (sizes 1 to 20, heat taking 10 to 30 s) the
buffer reaches a new target within about 6 minutes, at most a few
percent over; a small reactor is slower as it cannot fill the buffer
faster. A real reactor may heat more slowly: if the buffer runs over
the target and swings back, set a larger response (120 copes with
heat taking a minute).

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
  fuel only makes less radiation (`RadiationHelper.radiate`: times
  `1 - 0.95 * e^(-10 * e^(-0.0012 * fuel heat))`, about 95 % at 1000 °C
  and 28 % at 3000 °C), while fuel use stays the same: less energy from
  the same fuel. That is why there is no temperature limit, and why a
  reactor that makes only what is needed gets more out of its fuel.
- An actively cooled reactor does not fill its energy buffer; turbines
  make the energy (`br_turbine`).

## For programs

```lua
local reactor = require("pk.reactor")
local c = reactor.running     -- the controller of reactord, or nil
c.status                      -- stored, capacity, rods, produced, used, efficiency, ...
c:setTarget(80)
c.response = 120              -- seconds over which a gap is made up
c:setMode("manual", 30)
local sim = require("pk.reactor.sim").new()   -- the calls of br_reactor
```

The simulated reactor has made-up physics, except for the heat brake of
the mod; `sim.new({size = 10})` is a bigger one, `delay = 60` a slower one,
`rods = 40` one with more rods. The library never
prints or asks anything.

Tests: `python tools/net/net.py reactor` (needs lupa). Tested on the
PC and in Ocelot with the simulated reactor; not yet in game with a
real one.

## Files

| Path | What |
|---|---|
| `/etc/pk/reactor.cfg` | settings: `mode`, `target`, `level`, `address`, `sim`, `interval`, `response` |
| `/etc/rc.d/reactord.lua` | the rc service |
