# v831 / v832 — the freeze is inside g0245d_status()

## v831 read back as P5

The v831 photo (upright, near-field) decodes to `E135 / S0 / P5 / C18 / U2`.  The
label cell came out as `??` in the first pass because the whole-frame fit put `xl`
one cell early at `k=1.920`; printing the mask and ASCII of the first three cells
of row 2 by hand gave

```
cell0 mask=0x7f ('8')   <- sampling remnant from xl=182
cell1 mask=0x73 ('P')   <- the real label
cell2 mask=0x6d ('5')
```

so the row is `P5` and the label letter proves v831 was running.

`P=5` means rung 5 (`registerService()` returned) fired and rung 6, which sits
after the `g0245d_status("v746 match done")` call, did not.

## The correction that matters

`g0245d_status()` (`osfmk/arm/arm_init.c:1695`) does not paint the five-row
board.  It writes the console's last line and calls `g0245d_con_sync()`, then
`g0245d_pin_phase()`, `g0245d_pin_ufs()` and `g0245d_hex_dump()`.

The board is painted by `g0245d_live()` (`:2643`), which forwards to
`g0245d_phase()` -> `g0245d_big_status()` on every eighth call.

So a board showing `P5` only proves that *some* paint happened after checkpoint 5
was stored -- and the paint that produced it is the `g0245d_live(0x87, "blk")`
call inside `thread_block()`, which happened to land on the 1/8 throttle.  Two
consequences:

- the thread really did sleep (E135 = `thread_block_reason` returned), and
- checkpoint 6 never executed because it is sequenced *after* `g0245d_status()`
  returns, therefore the block is inside `g0245d_status()` itself.

## v832

1. Five gated checkpoints inside `g0245d_status()`: entry (6), after the console
   row and its `con_sync` (7), after `pin_phase` (8), after `pin_ufs` (9), after
   `hex_dump` (10).  Each one is guarded by `if (g0245d_ckpt >= 5u && ...)`, so
   the dozens of `g0245d_status()` calls earlier in the boot cannot push the
   counter up before the ladder reaches rung 5.
2. `g0245d_live()` throttle becomes
   `if (g0245d_ckpt < 5u && (g0245d_live_n & 7u) != 0u) return;` -- past rung 5
   every call repaints, so the counters on screen at the moment the thread sleeps
   are always current instead of one paint stale.
3. The rest of the ladder shifts: 11 after the virtual call returns, 12 after the
   trace, 13 before `iokitDaemonAvailable()`, 14 when it returns true, 15..18 the
   `adjustBusy()` quartet, 19..21 lockdown/vm/`bsd_init()`, 22..26 inside
   `bsd_init()`.
4. Row 2 label `P` -> `L`.

Reading: `L6` stuck in the console-row write, `L7` in `pin_phase`, `L8` in
`pin_ufs`, `L9` in `hex_dump`, `L10` means `g0245d_status()` completed and the
block is further on.

## Artifacts

```
v831  kernel.macho 56,389,632 B  2ac8ecec874e8a2ec157f4e36f6c2944
      boot.img     41,783,296 B  ffdbcd524858487bafceab5ee8962f2d   (watchdog 15:12:36)
v832  kernel.macho 56,389,632 B  6ffa51268d3e27adc3f7d56fc641a452
      payload      10,206,208 B  047f22f2d85980a55fd5a2f8e60672c3
      boot.img     41,783,296 B  e5d05c90300c4e8703416073814504b3   (15:41:03)
```
