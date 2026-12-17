# v822 readout — the last interrupt landed in our own board painter

19 frames, fitted per frame, 18 readable. The reading is essentially identical everywhere:

```
E128    P 0740 49FC    C18    U2
```

The two `P` rows concatenate to `0x074049FC`. Resolved against the kernel's `llvm-nm` symbol
table:

```
0x074049fc -> _g0245d_7s_rect + 0xc0     (next symbol _g0245d_fb_kva at -0xb8)
```

So the 18th and last interrupt hit inside the pixel loop of our own seven-segment board
painter, and no interrupt has arrived since.

That narrows things a lot:

1. **It is not a panic.** `panic()` already calls `g0245d_panic_early()`, which does
   `g0245d_step(99, "PANIC")`. A panic would have left `E = 99`; it reads 128, so no panic
   ever fired.
2. **`E=128` was actually painted.** The board is only repainted from `g0245d_phase()`, so
   seeing 128 on screen proves the repaint for the `0x80 "back"` step ran to completion —
   the freeze is *after* it.
3. `C=18` and `U=2` are both frozen: no new interrupts, no new thread selection. The
   interrupts are being blocked by PSTATE.I, which is expected on this path — it sits after
   `splsched()`.

So after v822 the only place left to hang is between the tail of `thread_invoke()` and the
point where `thread_block_reason()` unmasks interrupts:

```
thread_invoke:        ... 0x80 back  ->  assert  ->  thread_dispatch()  ->  return TRUE
thread_block_reason:  } while(!thread_invoke(...));  ->  splx(s)  ->  return wait_result
```

## v823 splits that into six steps

| Step | Site |
|---|---|
| 132 `disp` | entry of `thread_dispatch()` |
| 133 `dispd` | right after `thread_dispatch()` returns |
| 134 `splx` | after the `} while (...)`, before `splx(s)` |
| 135 `blkr` | after `splx(s)`, before `return self->wait_result` |
| 136 `cont` | entry of `thread_continue()` |
| 137 `ccall` | before `call_continuation()` |

The `thread_continue()` pair covers a second possibility: a thread that is switched in for the
first time goes through `thread_continue()`, and that function deliberately leaves interrupts
disabled for the idle and bootstrap threads (`enable_interrupts = FALSE`) — a natural place
for a masked spin.

## Reading note

Row 5 (`U`) occasionally decodes as `N` in the photos: `U` is 0x3e and `N` is 0x36, one
bottom segment apart, so a shadow on the bottom bar flips it. Go with the majority frame —
this round 10 frames read `U2` and 8 read `N2`, while `C18` and `E128` were never ambiguous.

## Artifacts

```
kernel.macho     56,389,632 B  md5 d1f6fc2420b5ab9ed31519a7eebbca12
kernel.macho.v823              md5 32c99c5653d66f6098c075add457bb5e
boot.img         41,783,296 B  md5 c7dd2cf0cf87d31e9d4584c5fdf7a86b
```

`error:` 0 lines. Not flashed automatically — the watchdog was retired after it surprised
everyone by firing the moment the phone appeared in fastboot.
