# v823 readout — splx already ran, the hang is after the block returns

20 frames, fitted per frame; 18 readable and all identical:

```
E135    P 0740 4A40    C18    U2
```

* `E = 135 = 0x87 "blkr"` sits after `splx(s)` and before `return self->wait_result`, so
  `thread_invoke()` came back (132/133 passed) and `splx(s)` executed (134 passed).
* `C = 18` is frozen even though `splx(s)` should have re-enabled interrupts. The only
  self-consistent explanation is that `thread_block_reason()` was entered from a caller that
  was already at `splsched`, so `splx(s)` restored the caller's level and interrupts stayed
  masked. This path is a masked spin by construction.
* `P = 0x07404A40` resolves against the v823 symbol table to `_g0245d_7s_rect + 0xc4` — the
  board's pixel loop again. Repainting is the only long IRQ-enabled work, which is why every
  last-interrupt address lands there; it is not the freeze site itself.

So the question is now a single one: who is blocking, and what does that caller do when the
block returns.

## v824 records the blocking caller

`thread_block()` and `thread_block_parameter()` now store `__builtin_return_address(0)` in
`g0245d_blk_ra` (with `g0245d_blk_con2` for the continuation) and add one step each —
`0x8a blkrt` / `0x8b blkpr`, i.e. 138/139.

Rows 1 and 2 of the board switch from "PC at the last interrupt" to "address of the blocking
caller" (high and low 16 bits in hex):

```
row0 E<step>   row1 P<caller high>   row2 P<caller low>   row3 C<interrupts>   row4 U<choose_thread>
```

The next photo gives one address that resolves to `lck_mtx_sleep_deadline`,
`semaphore_wait_continue` or another blocking site — and from there the follow-up question is
simply who holds that lock.

## Artifacts

```
kernel.macho     56,389,632 B  md5 c569f3365324fd7068d050aef120c836
kernel.macho.v824              md5 4a0b61717eeaf55050418ef5d7e44a74
boot.img         41,783,296 B  md5 03344f8ee64326ee7056438ea81e735c
```

`error:` 0 lines. Flashed by the watchdog at 2026-12-17 13:54:19.
