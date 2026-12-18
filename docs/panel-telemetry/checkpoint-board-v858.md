# Panel telemetry — checkpoint big-digit board (v833–v858)

During 2026-12-17/18 the panel readout was switched from a phase/bitmap grid to a
single-number **checkpoint board**: `g0245d_ktok(n)` records the highest boot
checkpoint reached in `g0245d_ckpt` and, when `n` is inside the active window,
clears the panel and draws `n` as large white digits on black (one glyph is
192×384 px, 24× the base font). Only one number is shown at a time.

## Window guard (restored in v858)

`v854` accidentally dropped the two lines that guard the window while replacing the
drawing block, so every later `ktok(n)` repainted and the panel showed the *last
call* rather than the *highest reached* checkpoint. v858 restores the guard before
the clear:

```c
idx = g0245d_stripe_index(n);
if (idx == 0u || idx <= last_str) return;
last_str = idx;
/* clear panel, draw n */
```

## Current window: K105..K125 (slot = n − 104)

| K | Site |
|---|---|
| 105 | end of `bsd_init()` (after `machine_timeout_bsd_init()`) |
| 106 | before `bsd_init()` returns |
| 107 | `kernel_bootstrap_thread`: after `bsd_init()` returns |
| 108 | after `kdebug_free_early_buf()` |
| 109 | after `serial_keyboard_init()` |
| 110 | after `vm_page_init_local_q()` |
| 111 | after `thread_bind(PROCESSOR_NULL)` |
| 112 | after `vm_free_delayed_pages()` |
| 113 | immediately before `vm_pageout()` | 
| 114 | `bsd_utaskbootstrap()`: after `cloneproc()` |
| 115 | after `proc_find(1)` |
| 116 | after `zalloc_first_proc_made()` |
| 117 | after `proc_signalend` / `proc_transend` |
| 118 | after `act_set_astbsd()` |
| 119 | after `ipc_task_enable()` |
| 120–122 | `bsdinit_task` / `bsd_init` tail around `load_init_program(p)` |
| 123–125 | `kern_exec.c` `load_init_program_at_path()` retry / failure path |

## Reading

The screen shows a single decimal number = the checkpoint reached.  Scripts:
`pipeline/decode7seg.py` and `pipeline/read-panel.py` (image processing + OCR, not a
multimodal guess).  A number that stays constant means the boot stopped at that
checkpoint; numbers outside the window are not painted.

## Pitfalls

- Do not drop the window guard: without it the panel shows the last call, not the
  highest checkpoint (v854 regression).
- `g0245d_trace` / `g0245d_tracev` link to weak no-op stubs in this tree; use
  `kprintf` (or the checkpoint board itself) for diagnostics.
- `iso_font` is indexed by raw ASCII (`iso_font + (unsigned char)c * 16`), not by
  `c - 0x20`.
- Keep the readout path decoupled from the full status board: v833–v835 showed the
  board repaint itself could freeze boot (`g0245d_status` / `pin_draw` path).
- The same image can stop at different checkpoints across boots (K119 / K128 /
  K113 observed) — confirm a stall with the window guard active and ideally repeat it.
