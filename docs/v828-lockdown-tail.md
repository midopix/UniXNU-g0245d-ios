# v828 — the block is inside PE_lockdown_iokit(), after matching

## What the v827 board said

18 s, 18 frames, 16 usable (k climbs from 0.467 to 0.58), all agreeing:

```
E135    S0    L0    C17    U2
```

**`L=0`** is the decisive digit.  Checkpoint 1 is written in `startup.c` *after*
`PE_lockdown_iokit()` returns, and it never fired — so `PE_lockdown_iokit()` itself never
returned and the block is inside it.

That function has only three lines: a trace, `StartIOKitMatching()`, and a trace.  And the
`"v746 match done"` phase label *was* printed (the phase index stopped at 23), so
`gRootNub->startIOServiceMatching()` returned normally.  What is left is the short tail of
`StartIOKitMatching()`:

```c
if (OSKext::iokitDaemonAvailable()) {
	IOService::getServiceRoot()->adjustBusy(1);
}
```

`adjustBusy()` is `lockForArbitration(); _adjustBusy(delta); unlockForArbitration();`
(`IOService.cpp:5419`) and goes through `IORecursiveLock`.  `E135` is exactly the step after
`thread_block_reason()` returns, which fits "slept on the arbitration lock and nobody woke it".

## v828 turns that tail into a 14-rung ladder

The checkpoint counter only does `max`, so its values must increase strictly in execution order.
v827's 1..8 were renumbered to 8..15 to free 2..7 for this gap:

| Value | Site |
|---|---|
| 2 | after `startIOServiceMatching()` returns (`IOStartIOKit.cpp`) |
| 3 | `OSKext::iokitDaemonAvailable()` true, inside the `if` |
| 4 | entered `IOService::adjustBusy()`, lock not yet taken |
| 5 | `lockForArbitration()` returned (lock acquired) |
| 6 | `_adjustBusy()` returned |
| 7 | `unlockForArbitration()` returned |
| 8 | `PE_lockdown_iokit()` returned (`startup.c`) |
| 9 | `vm_set_restrictions()` returned |
| 10 | before the `bsd_init()` call |
| 11 | `bsd_init()` entry |
| 12 | after `console_kmap()` |
| 13 | after `throttle_init()` |
| 14 | after `printf(copyright)` |
| 15 | after `kauth_init()` |

Reading table:

| Reading | Conclusion |
|---|---|
| `L=2` | stuck in `iokitDaemonAvailable()`, or the `if` was never taken |
| `L=3` | stuck in `getServiceRoot()` or entering `adjustBusy()` |
| `L=4` | **stuck in `lockForArbitration()`** — someone holds the lock and never releases it |
| `L=5` | lock taken; stuck inside `_adjustBusy()` (provider walk / `applyToInterestNotifiers`) |
| `L=6` | stuck in `unlockForArbitration()` |
| `L≥8` | past lockdown; continue with the §43 table |

If it reads `L=4` the remedy is clear.  That call exists so the registry stays busy until the IOKit
daemon finishes launching — the comment in the `#if !NO_KEXTD` block says so — and this machine has
no kextd at all, so it can be skipped for bring-up exactly like the trust cache and
`kperf_init_early()`:

```c
#if !NO_KEXTD
	if (OSKext::iokitDaemonAvailable()) {
		IOService::getServiceRoot()->adjustBusy(1);
	}
#endif
```

After that skip the next build should be judged by whether `S` starts moving.

## Decoder note

The same board read `E135` on some frames and `E1351` on others with no change on the device.  The
`E1351` frames have k≈0.58, xl≈65, where the phone's right border lands inside cell 5's right-hand
segment samples; the `E135` frames have k≈0.47–0.56 and the shrunken sampling windows miss it.
Prefer the frames with all five bars and the largest k, and drop any trailing cell whose mask is
`0x06`.

## Artifacts

```
kernel.macho     56,389,632 B  md5 f6760b06dca88d6059acf8f0aa7ab897
kernel.macho.v828              md5 fb4acc1169fdae7935498a5204d671c3
boot.img         41,783,296 B  md5 c6dcc7d508ca32f08dbb00a145458fdd
```

`error:` 0 lines.  Flashed at 2026-12-17 14:40:10.
