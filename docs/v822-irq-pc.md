# v822 — it is not asleep, it spins with IRQs masked

## What the v821 video says

18 s, 18 frames, fitted per frame; the reading is stable on all 13 readable frames:

```
E128   U2   N0   C18   S0
```

Rows 4 and 5 do not decode reliably with fixed-cell sampling (the string length changes
with the value), so they were re-checked two other ways — dark-column runs with a
per-glyph bounding box (`bbox821.py`) and a straight ASCII render of the bar (`art821.py`):

* row 4 is `C18` — three glyphs `C 1 8`; the trailing "1" the grid decoder saw is the
  phone's right bezel, a dark vertical column.
* row 5 is `S0`.

What each one means:

| Reading | Meaning |
|---|---|
| `E128` | `machine_switch_context()` in `thread_invoke()` **returned** — a thread was switched back in |
| `N0` | `cpu_idle()` was **never entered** |
| `S0` | `thread_select()` **never reached the idle decision point** |
| `C18` | the machine has taken **18 interrupts in total**, then no more |
| `U2` | still only two `choose_thread` calls |

So the WFI theory is refuted by our own data: had it gone to sleep, `N` would climb. The
real shape is that the code after the switch-back spins **with interrupts masked** — holding
a lock, or with an `spl` that never got restored — so PSTATE.I blocks the tick, there is no
reschedule, and the panel keeps the last frame. `C18` is the interrupt total at the moment the
spin began, which matches the earlier v816 observation that `t=` also stopped.

## v822: show where the last interrupt hit

`sleh_irq()` / `sleh_fiq()` now record `get_saved_state_pc(state)` into a new global
`g0245d_irq_pc` (plus `g0245d_irq_sp`) on every interrupt. The board becomes:

```
row0  E<step>        row1  P<PC high 16 bits, hex>
row2  P<PC low 16>   row3  C<interrupts>      row4  U<choose_thread calls>
```

The next photo yields a 32-bit PC that can be looked up in the symbol table, which names the
function containing the spin — far harder evidence than another round of guessing about locks.

## Decoder correction

Rows whose string length varies cannot be read with a fixed five-cell grid:
`g0245d_7s_row()` lays out five cells, but `C18` occupies three and `C1810` occupies five, so
the sample points shift. The reliable approach is to find the glyphs first — dark column runs,
then a bounding box, then sample the seven segments relative to that box. `bbox821.py` does
that, but it is polluted by the phone bezel's dark columns at x≈0 and x≈690, so the frame has
to be cropped inside the bar before use.

## Artifacts

```
kernel.macho     56,389,632 B  md5 7d9ed4b5593916449efa538ad4f21c59
                               sha256 ceddb1ebd906bcc0ffa6c004a48c70cc6439e100269c827a343bfd74554b93d7
kernel.macho.v822              md5 a0c01d9f6fc60a7b4b3792f795070387
boot.img         41,783,296 B  md5 067d65363d8847f423bfe573cb43bcba
```

`error:` 0 lines. Flashed by the watchdog at 2026-12-17 13:32:44.
