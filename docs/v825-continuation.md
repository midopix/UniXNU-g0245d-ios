# v825 — show which continuation was entered

## What the v824 board said

20 frames, 14 readable (the phone was held further away this time, k dropped from 0.59 to
0.56 and the first frames only found three bars), all agreeing:

```
E135    P 0741 16FC    C18    U2
```

`0x074116FC` resolves against the v824 symbol table to `_Call_continuation + 0x5c`, and the
disassembly explains why that matters:

```
fffffff0074116f8: blr  x20                  <-- call the continuation
fffffff0074116fc: mrs  x0, TPIDR_EL1        <-- this is +0x5c
fffffff00741700: b    _thread_terminate      <-- where a returned continuation lands
```

`+0x5c` is the instruction immediately after `blr x20`.  So the "blocking caller return
address" that `thread_block()` recorded is that address, which means this block was entered
straight from a continuation's entry point: `blr x20` sets LR to `+0x5c`, and the continuation
handed that LR unchanged into the blocking path (a tail call), or the continuation pointer
itself points into the blocking path.

There is also a sharp detail worth keeping in mind: **if a continuation ever `ret`s, control
falls straight into `thread_terminate`** — the "continuation returned" bug shows up as a
thread being terminated rather than continuing.

## v825 puts the continuation pointer on the board

`Call_continuation` already had the instrumentation: `g0245d_ce_con` holds `x0` at entry, i.e.
the continuation pointer.  Rows 1 and 2 now show it, high and low 16 bits in hex:

```
row0 E<step>   row1 P<continuation high>   row2 P<continuation low>   row3 C<interrupts>   row4 U<choose_thread>
```

Three outcomes, each with a clear reading:

| What it resolves to | What it means |
|---|---|
| somewhere on the `thread_terminate` path | the continuation returned; the thread went into termination (a real bug) |
| an `lck_mtx_*` continuation such as `lck_mtx_lock_contended` | blocked on a mutex |
| `semaphore_wait` / `thread_block` and friends | an ordinary wait; next question is who should wake it |

## Decoder note from this round

With the phone further away `k` dropped from 0.59 to 0.56, and on the first frames `find_bars`
found only three bars because the lower two were cropped out of frame.  Frames with fewer than
five bars must be skipped rather than used for calibration; `decode_rec.py` fits each frame on
its own and only uses frames where all five bars are present.

## Artifacts

```
kernel.macho     56,389,632 B  md5 fcc4e156ff6bf16a2eedc98882075f10
kernel.macho.v825              md5 7f7019978eda2f23998b6b0a30fbc50d
boot.img         41,783,296 B  md5 e02074e5b5e2d6c697ae89517509e1d2
```

`error:` 0 lines. Flashed by the watchdog at 2026-12-17 14:01:30.
