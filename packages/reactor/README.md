# reactor

Regulates a passively cooled reactor of the mod Extreme Reactors
(1.12.2-0.4.5.68): the control rods keep the energy buffer at a target,
50 % unless set. The reactor then makes as much as the machines take,
keeps a reserve, and burns no fuel for a full buffer.

Version 0.1.1. Needs OpenOS and a computer connected to the Reactor
Computer Port. In game: `man reactor`.

## Use

```sh
pk install reactor
reactor on               # start reactord, now and at every boot
reactor                  # status
reactor target 80        # keep the buffer at 80 %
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
- Auto mode is a PI controller. Above the target the rods go in at
  once, by `kp` = 2 percent per percent of the buffer (the quick part).
  While the buffer is off target, their base level moves by `ki` =
  0.005 percent per percent and second (the learning part), until the
  rods sit where production meets use. Switching to auto starts from
  where the rods are, without a jump.
- In manual mode the rods stay at the level given.
- *Used* in the status is computed: production minus what stayed in the
  buffer. With a full buffer it is only an upper bound, as the surplus
  is lost; the status then says so.
- *Yield* is RF per mB of fuel, averaged over about a minute. A cooler
  reactor has a higher yield (see below).

In the simulated reactor (sizes 1 to 20, load stepping up 2.5 times)
the buffer settles at the target without swinging, and comes back
within minutes after the step. A real reactor may be slower or faster;
if the rods swing, lower `kp` and `ki` in the settings.

## The mod

Read in the ExtremeReactors 1.12.2-0.4.5.68 jar (class
`ReactorComputerPeripheral`), ZeroCore 1.12.2-0.1.2.9 and OpenComputers
(master-MC1.12); the first point also tested in game:

- **Numbers must be floats**: `getControlRodLevel(0.0)`, not `(0)`. With
  Lua 5.3 OpenComputers passes an integer as a Java Long
  (`ExtendedLuaState.scala`), and ZeroCore takes only a Double
  (`LuaHelper.getDoubleFromArgs`). Tested in game: with `0` the call
  fails, with `0.0` it works.
- **A failing call gives `nil` and a message**, it does not raise an
  error: ZeroCore wraps every error in a RuntimeException, which
  OpenComputers returns as nil and its message
  (`NativeLuaArchitecture.scala`).
- **Calls that set something** (`setAllControlRodLevels`, `setActive`,
  ...) run on the next server tick and return nothing. Their errors,
  e.g. a level outside 0-100 or an integer, only go to the server log;
  the rods then stay where they are.
- The port is the component `br_reactor`, also when ComputerCraft is
  installed; all its calls are direct, up to 100 per tick
  (`PeripheralAnnotation.java`).
- Besides the single calls there are `getEnergyStats()`,
  `getFuelStats()`, `getControlRodsLevels()` and
  `setControlRodsLevels({...})`.
- The buffer holds 10,000,000 RF, whatever the size of the reactor.
- While active the reactor burns fuel even when the buffer is full; the
  surplus is lost.
- Rod indices start at 0, in no fixed order.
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
c:setMode("manual", 30)
local sim = require("pk.reactor.sim").new()   -- the calls of br_reactor
```

The simulated reactor calls like the real port (floats, nil and a
message, setting a tick later, errors in `r.serverLog`) and has
made-up physics, except for the heat brake of the mod; `sim.new({size = 10})` is a bigger one. The library never
prints or asks anything.

Tests: `python tools/net/net.py reactor` (needs lupa). Tested on the
PC and in Ocelot with the simulated reactor; not yet in game with a
real one.

## Files

| Path | What |
|---|---|
| `/etc/pk/reactor.cfg` | settings: `mode`, `target`, `level`, `address`, `sim`, `interval`, `kp`, `ki` |
| `/etc/rc.d/reactord.lua` | the rc service |
