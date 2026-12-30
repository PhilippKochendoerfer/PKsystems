# reactor-ui

Shows and switches the reactor regulation of the package
[reactor](../reactor/) on the screen.

Version 0.1.1. Needs OpenOS, the packages [reactor](../reactor/) and
[ui](../ui/), and a screen (tier 2 or better). In game: `man reactor-ui`.

## Use

```sh
pk install reactor-ui
reactor on        # the regulation must run
reactor-ui
```

The screen shows the energy buffer and its target, the rods, what is
produced and used, the yield (RF per mB of fuel), the heat and the
fuel, once a second. **Auto** and **Manual** switch the mode; **-10**,
**-1**, **+1**, **+10** move the target in auto mode and the rods in
manual mode. In auto mode **Response** sets over how many seconds the
buffer makes up a gap to the target: fewer is faster, more is calmer
(see `man reactor`). Changes are kept in `/etc/pk/reactor.cfg`, as with the
`reactor` command.

Any key quits. The regulation goes on: it runs in the rc service
`reactord`, this program only shows it.

## How it works

- `ui.run(view, {every = 1})` builds the screen once a second from
  `reactor.running` (the controller of reactord) and redraws what
  changed.
- `fit = true` gives the screen the smallest resolution the content
  fits in, keeping its aspect ratio: 74×23 on a tier 3 screen, so
  everything is about twice as big.
- Clicks call `reactor.change`, the same function the `reactor` command
  uses.

Tested in Ocelot (GPU tier 3) with the simulated reactor; not yet in game.
