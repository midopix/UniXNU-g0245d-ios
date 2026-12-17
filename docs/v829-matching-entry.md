# v829 — the freeze is at or before startIOServiceMatching() returns

## What the v828 board said

```
E135    S0    L0    C17    U2
```

`C17`, `U2` and `S0` are unchanged from v827, so nothing this version added ever ran.  Checkpoint 2
sits right after `g0245d_status(ok ? "v746 match done" : ...)` in `IOStartIOKit.cpp`, i.e. after
`startIOServiceMatching()` returns.  Reading `L=0` therefore has one explanation:

**the freeze happens before `startIOServiceMatching()` returns — inside that call.**

That does not contradict the earlier reading, it corrects an assumption: "the phase stopped at 23"
came from the v817/v819 boards, which still displayed the phase index.  Since v826 the checkpoint
row replaced it, so **the phase index is not visible any more**, and "match done was already
printed" is not a safe premise for these builds.

## v829 adds two rungs in front and makes the board identify itself

| Value | Site |
|---|---|
| **1** | `PE_lockdown_iokit()` entry (`pe_init.c`, before `StartIOKitMatching()`) |
| **2** | `StartIOKitMatching()` entry (`IOStartIOKit.cpp`, before `startIOServiceMatching()`) |
| 3 | `startIOServiceMatching()` returned (was 2) |
| 4 | `iokitDaemonAvailable()` true (was 3) |
| 5 | entered `adjustBusy()`, lock not taken (was 4) |
| 6 | arbitration lock acquired (was 5) |
| 7 | `_adjustBusy()` returned (was 6) |
| 8 | `unlockForArbitration()` returned (was 7) |
| 9 | `PE_lockdown_iokit()` returned (was 8) |
| 10–17 | the rest shifted by two (vm restrictions, before bsd_init, bsd_init entry, console_kmap, throttle, printf, kauth) |

Reading table:

| Reading | Conclusion |
|---|---|
| `N=0` | not even `PE_lockdown_iokit()` entry — stuck in `kernel_startup_initialize_upto(STARTUP_SUB_LOCKDOWN)` |
| `N=1` | entered `PE_lockdown_iokit()` but not `StartIOKitMatching()` |
| `N=2` | **stuck inside `startIOServiceMatching()`** |
| `N≥3` | matching returned; continue with the v828 table |

## The board now carries a version letter

v827 and v828 boards are pixel-identical, so a photo cannot say which build is running — that
cost a round here.  From v829 the second row label changes from `L` to **`N`**:

```
E<step>   N<checkpoint>   S<bsd stages>   C<interrupts>   U<choose_thread>   <- v829
E<step>   L<checkpoint>   S<bsd stages>   C<interrupts>   U<choose_thread>   <- v827/v828
```

The label is the version.  Rotate through the letters the seven-segment table has (`P S E L A U C N`)
so each build is identifiable from a photo.

## Artifacts

```
kernel.macho     56,389,632 B  md5 0174e53bec0e7a8ddc318d455b4f81b4
kernel.macho.v829              md5 fa211daa1af574cc548abe70490cf377
boot.img         41,783,296 B  md5 bdd7a14f5537c0dadfc3e1b42bc97aaf
```

`error:` 0 lines.  Flashed at 2026-12-17 14:47:23.
