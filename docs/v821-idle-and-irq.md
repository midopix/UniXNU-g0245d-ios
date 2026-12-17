# v821 — the thread comes back, then the machine goes quiet

## What the v820 video says

19 s, 19 frames at 1 fps. Eighteen readable frames agree exactly:

```
P23   U2   E126   L126   A0000
```

Three hard facts:

1. `E = 126 = 0x7e = "got"` — the last marker added inside
   `sched_clutch_choose_thread()`, sitting after `run_queue_dequeue()` and before
   `return thread;`. So it **did** hand a thread back.
2. `L` is also 126 — nothing third-party wrote the global; the instrumentation value
   is the truth.
3. `U = 2`, frozen for the whole 19 seconds. `g0245d_cl_n` counts entries to
   `choose_thread`. The machine has entered it **twice since power-on**. The second
   entry walked all the way to 126, returned a thread, and there was never a third.

So "it dies inside choose_thread" is wrong. The shape is: **the thread is handed back,
the switch happens, and then the world stands still.**

The one explanation that fits everything: the handed-back thread is idle, the CPU parks in
`cpu_idle()`'s WFI, and **no timer interrupt ever arrives** — which lines up exactly with
GICv3 still being unimplemented (it has been on the explicit "not doing it" list since the
v6xx rounds; only a few `g0245d_gicr_*` weak probes exist). With no interrupt source, a WFI
never returns and the panel keeps showing the last frame.

v821 measures this instead of guessing.

## v821 changes

The board becomes five counters (labels E/U/N/C/S, all present in the glyph table):

| Row | Meaning | How to read it |
|---|---|---|
| E | exec step | which of 127 `sw` / 128 `back` / 129 `idle` / 130 `wfi` / 131 `wok` it reached |
| U | clutch choose_thread entries | still 2, or climbing once the scheduler comes back to life |
| N | `cpu_idle()` entries | climbing = keeps waking with nothing to run; frozen = parked in the first WFI |
| C | interrupts taken (every IAR read in `sleh_irq`) | **frozen = the timer really never fires** — this is the decisive one |
| S | `thread_select()` runs that reached the idle decision point | separates "decided there is nothing to run" from "never got there" |

Five new steps: `0x7f sw` before `machine_switch_context()` and `0x80 back` after it in
`thread_invoke()`; `0x81 idle` on entry to `cpu_idle()`, `0x82 wfi` just before the WFI,
`0x83 wok` after it wakes.

The A row is retired: it is the only bar that shows horizontal dithering in every photo,
and it has read 0000 all day. S takes its place.

## Decoder lesson

This round had to fit **every frame separately**. `k` moves between 0.581 and 0.608 across
the 19 frames (the hand holding the phone drifts), and the old "pick the best frame, reuse
its fit" pass turned most frames into `?`. Fitting per frame and then comparing the decoded
strings gave 18 identical readings.

## Artifacts

```
kernel.macho     56,389,632 B  md5 b16f21f16e7b0117fd4e1a21caa780b7
                               sha256 40c708192fe006f48173dedf10cf69cd27f4f0420d48a5f39ab94230ed9e0e72
kernel.macho.v821              md5 59e16064d99d50fc5e645b2b1158da23
boot.img         41,783,296 B  md5 688473dbf95960b82ba569b92c85ba02
```

`error:` 0 lines. Watchdog armed at 13:24:24 for 24 h; the device was not in fastboot at
that moment, so it flashes as soon as it shows up.
