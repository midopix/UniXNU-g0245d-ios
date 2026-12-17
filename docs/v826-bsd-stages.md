# v826 — count bsd_init stages instead of guessing at the block

## What the v825 board said

11 s, 11 frames, 9 with all five bars (k≈0.58):

```
E135    P 0000 0000    C18    U?
```

`P` was the continuation pointer that `Call_continuation` received in `x0`.  Reading zero means
`g0245d_ce_con` was never written with a non-zero value before the freeze: **no thread on this
machine was started through `Call_continuation`**.  So the v824 clue (`LR = _Call_continuation +
0x5c`) belongs to an earlier phase of the boot; the freeze itself is a block on the
`Switch_context` return path, not a freshly started continuation.

Worth noting for later: the instruction after `blr x20` in `Call_continuation` is a branch to
`thread_terminate`, so a continuation that ever returns drives the thread into the termination
path.  That is a separate wrong-code path to test when the boot gets further.

## Why the phase number misled us

Inside `PE_lockdown_iokit()`, `"v746 match done"` is the last point that emits a phase label.
Everything between it and `bsd_init()` only emits trace lines, which the panel does not show.  So
"the phase count stopped at 23" says nothing about matching: the boot is most likely already
inside `bsd_init()`, and no label is printed there.

## v826 counts bsd_init stages

Three changes:

1. `bsd_init.c`: the `bsd_init_kprintf` macro now does `g0245d_bsd_n++`.  That macro is private to
   `bsd_init.c`, so the counter means exactly "how many bsd_init stages were announced" — there
   are 45 of them in the file.
2. `startup.c`: two new steps, 144 `lkd` after `PE_lockdown_iokit()` returns and 145 `vmres` after
   `vm_set_restrictions()` returns.
3. Board rows 1 and 2 are now `S<bsd stage count>` and `L<phase count>`; the continuation rows
   were spent and returned nothing.

```
row0 E<step>   row1 S<bsd_init stages>   row2 L<phase count>   row3 C<interrupts>   row4 U<choose_thread>
```

Reading table:

| Reading | What it means |
|---|---|
| `E=144/145` with `S=0` | never reached bsd_init; stuck in lockdown or vm_set_restrictions |
| `E=135` with `S=0` | reached the bsd_init call but not even the first stage |
| `E=135` with `S=N` (N≥1) | reached bsd_init stage N; N names it against the source order |
| `S` never moves | never entered bsd_init at all, so the problem is inside `PE_lockdown_iokit()` |

Stage order with source lines: `dev_kmem_init` 609, `kauth_init` 614, `process_name` 642,
`get_bsdthread_info` 666, `kauth_cred_create` 728, `chgproccnt` 761, `kmem_suballoc` 768,
`bsd_bufferinit` 784, `IOKitInitializeTime` 797, `vfsinit` 801, `proc_uuid_policy_init` 835,
`mbinit` 846, `audit_init` 856, `knote_init` 861, `eventhandler_init` 865, `aio_init` 869,
`pshm_cache_init` 874, `psem_cache_init` 876, `nwk_wq_init` 884, `dlil_init` 886, `socketinit`
890, `domaininit` 892, `skywalk_init` 900, `memorystatus_freeze_init` 916, `memorystatus_init`
922, `sysctl_mib_init` 926, `bsd_autoconf` 938, `loopattach` 956, `ether_family_init` 972,
`net_init_run` 1007, `inittodr` 1011, `setconf` 1018, `vfs_mountroot` 1024, `VFS_ROOT` 1070,
`siginit` 1247, then the imageboot-only stages.

## Artifacts

```
kernel.macho     56,389,632 B  md5 ba8d8fde2ae4c54ac8225946f5f1f694
kernel.macho.v826              md5 ae15786d39060358e1a05dbbcb135f5a
boot.img         41,783,296 B  md5 f23903caa5a15e814f3aaacbab171440
```

`error:` 0 lines. Flashed by hand at 2026-12-17 14:18:32 (the device was already in fastboot).

v825 for the record: `kernel.macho` md5 `fcc4e156ff6bf16a2eedc98882075f10`, `boot.img`
`e02074e5b5e2d6c697ae89517509e1d2`, flashed by the watchdog at 14:01:30.
`flash-history.csv` now carries both versions and `state.json` is at v826.
