# OpenComputers 1.8.8: GPU costs and limits

Reference for writing fast drawing code. Everything here was **read in the
source code** of OpenComputers 1.8.8 for Minecraft 1.12.2 (tag
`1.12.2-forge/1.8.8`). Nothing has been measured in Ocelot or in game yet.
Values are the defaults; a server can change most of them (see
[Configuration](#configuration)). PKsystems must run smoothly with the
defaults (D20).

Sources (all at tag `1.12.2-forge/1.8.8` in
[MightyPirates/OpenComputers](https://github.com/MightyPirates/OpenComputers)):

- `src/main/scala/li/cil/oc/server/component/GraphicsCard.scala`
- `src/main/scala/li/cil/oc/server/machine/Machine.scala`
- `src/main/scala/li/cil/oc/Settings.scala`
- `src/main/resources/application.conf`

## Call budget

Every computer gets a budget once per game tick (20 times per second).

- Budget per tick = average of `callBudgets` over all installed CPUs and
  memory modules. Defaults by tier: **0.5 / 1.0 / 1.5**.
  Example: CPU T3 + 2× RAM T2 → (1.5 + 1.0 + 1.0) / 3 ≈ 1.17.
- Every *direct* call costs `1 / limit` of its callback. The default
  `limit` was not read.
- GPU drawing calls cost extra (tables below).
- When the budget runs out, the call fails internally and the program
  continues in the next tick. It does not crash; it gets slower.

## Drawing costs

Charged **only when the active buffer is the screen** (buffer 0).
Drawing into a GPU buffer costs nothing.

| Call | GPU T1 | GPU T2 | GPU T3 | Note |
|---|---|---|---|---|
| `set` | 1/64 | 1/128 | 1/256 | |
| `fill` | 1/32 | 1/64 | 1/128 | |
| `copy` | 1/16 | 1/32 | 1/64 | |
| `setBackground` / `setForeground` | 1/32 | 1/64 | 1/128 | |
| `setPaletteColor` | 1/2 | 1/8 | 1/16 | plus a pause of 0.1 s |
| getters, `setActiveBuffer`, `allocateBuffer`, `freeBuffer` | – | – | – | only the direct-call cost |

Energy is charged as well (`power.cost.gpu*`), small compared to the budget.
A call that fails for lack of energy has already spent its budget.

## Copying a buffer (`bitblt`)

| From → to | Budget cost |
|---|---|
| buffer → buffer | 0 |
| screen → anything | 0 |
| unchanged buffer → screen | 0.001 |
| changed buffer → screen | `bitbltCost × 2^(tier−1) × (source width × source height) / (max width × max height of the GPU tier)` |

With the default `bitbltCost` 0.5, a changed buffer as large as the GPU's
maximum resolution costs **0.5 / 1.0 / 2.0** on T1 / T2 / T3. The cost
depends on the size of the **whole source buffer**, not on the copied area.

If the cost exceeds the GPU's credit (0.5 / 1.0 / 1.5 by tier), the first
attempt fails and the retry continues after a pause. With defaults this
only happens on T3, for buffers larger than 3/4 of the maximum area.

Not read: how a buffer becomes "unchanged" again (`GpuTextBuffer`).

## Resolution and video memory

| GPU | Max resolution | Colour depth | Video memory for buffers |
|---|---|---|---|
| T1 | 50 × 16 | 1 bit | 800 cells (1 screen) |
| T2 | 80 × 25 | 4 bit | 4 000 cells (2 screens) |
| T3 | 160 × 50 | 8 bit | 24 000 cells (3 screens) |

- A `w × h` buffer uses `w × h` cells. The screen itself does not count.
- The usable resolution is the smaller of GPU and screen maximum.
- Max resolutions are hard-coded, not configurable.

## Configuration

In the server's OpenComputers config file:

| Key | Default | Effect |
|---|---|---|
| `computer.callBudgets` | `[0.5, 1.0, 1.5]` | budget per tick by tier |
| `gpu.bitbltCost` | `0.5` | base price for copying a buffer to the screen |
| `gpu.vramSizes` | `[1, 2, 3]` | video memory in multiples of the max resolution |
| `power.cost.gpuSet` etc. | various | energy per call |

The defaults of `gpu.bitbltCost` and `gpu.vramSizes` were taken from the
fallback values in `Settings.scala`; the lines in `application.conf` were
not read word for word.
