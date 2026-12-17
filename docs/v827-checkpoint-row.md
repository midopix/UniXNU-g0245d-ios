# v827 — a checkpoint row that a later step cannot paint over

## What the v826 board said

19 s, 19 frames, 18 with all five bars (k≈0.58), every one the same:

```
E135    S0    L64    C20    U2
```

`S=0` is the headline: `bsd_init_kprintf` never ran, so **`bsd_init()` never announced a single
stage**.  `C` went from 18 to 20 (this version paints two extra steps, so two more interrupts),
and `U=2` is still frozen at two `choose_thread` calls.

### The trailing digit in `E1351` is the phone's right edge, not data

Per-cell masks for that row are `['0x79','0x06','0x4f','0x6d','0x06']`, i.e. `E`,`1`,`3`,`5`,`1`.
Rendering the row as ASCII shows the only dark pixels in cell 4 (x≈581–709) are the phone's right
border column, which falls inside the two right-hand segment samples and produces `0x06`.  Rows
1–3 read `0x00` in that cell because the border drifts a little further right at lower y.
So the value is **`E=135`**, the same phantom that once turned `C18` into `C181`.  Any trailing
digit whose mask is `0x06` at the end of a row should be treated as the border.

## Why v826 still could not localise the block

The `E` row holds one number: the last step written.  The two new steps v826 added (144 after
`PE_lockdown_iokit()` returns, 145 after `vm_set_restrictions()` returns) would be overwritten by
`thread_block()`'s 135 the moment the block happens, so `E135 + S0` has two readings and no way to
tell them apart:

- the boot got past lockdown and into `bsd_init()`, stuck before `throttle_init()` / `printf(copyright)`;
- it never left `PE_lockdown_iokit()` — after `StartIOKitMatching()` returns there is still
  `IOService::getServiceRoot()->adjustBusy(1)` (`IOStartIOKit.cpp:251`), which can take the
  registry lock.

## v827 adds `g0245d_ckpt`

A second counter that only ever moves forward (`if (n > g0245d_ckpt) g0245d_ckpt = n;`), so no
later step can erase it.  Board row 2 changes from `L<phase count>` to `L<checkpoint>`:

```
row0 E<step>   row1 S<bsd_init stages>   row2 L<checkpoint>   row3 C<interrupts>   row4 U<choose_thread>
```

Eight checkpoints in execution order:

| Value | Site |
|---|---|
| 1 | `PE_lockdown_iokit()` returned (`startup.c`) |
| 2 | `vm_set_restrictions()` returned (`startup.c`) |
| 3 | before the `bsd_init()` call |
| 4 | `bsd_init()` entry, first statement |
| 5 | after `g0245d_console_kmap()` |
| 6 | after `throttle_init()` |
| 7 | after `printf(copyright)` |
| 8 | after `kauth_init()` |

Reading table:

| Reading | Conclusion |
|---|---|
| `L=0` | `PE_lockdown_iokit()` never returned — stuck in `adjustBusy()` or the tail of matching |
| `L=1` | lockdown returned; stuck in `vm_set_restrictions()` |
| `L=2` | stuck around the `bsd_init()` call itself |
| `L=4` | inside `bsd_init`, stuck in `console_kmap()` |
| `L=5/6/7` | stuck in `throttle_init()`, `printf(copyright)`, `kauth_init()` respectively |
| `L=8` with `S=0` | past `kauth_init`; then `S` should move |

## Build notes

`g0245d_ckpt` is defined near the bottom of `arm_init.c` with the other board globals, but the
drawing function sits above it, so using it directly fails with
`use of undeclared identifier 'g0245d_ckpt'` (`arm_init.c:1485`).  Every cross-function global in
that file needs its own `extern` declaration inside the drawing block — do not rely on the
definition being earlier.  Also: replacing the row-2 block left a duplicate
`*p = 0; g0245d_7s_row(...)` pair behind, drawing the row twice; the fix script removes it and the
result has to be eyeballed with `sed -n` afterwards.

## Artifacts

```
kernel.macho     56,389,632 B  md5 68d1cc1c353dad61c8425f44a32f58b3
kernel.macho.v827              md5 17005a50a4b224a525cca1e72f4ae8d1
boot.img         41,783,296 B  md5 8ece363e0c1bce5130b91557db557661
```

`error:` 0 lines.  Flashed at 2026-12-17 14:34:09.
