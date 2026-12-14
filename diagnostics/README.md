# diagnostics — recorded history

Working scripts that produced a past result and are kept as evidence, not as a
supported entry point. Nothing here needs to run for the current line; the live
tooling stays in `scripts/` and `scripts/linux/`.

| Directory | Contents | Count |
| --- | --- | --- |
| `versions/` | `patch_vNNN.py` — the source patch that produced version NNN (pre-v774 only) | 178 |
| `builds/` | `build-vNNN-all.sh` — one-off build drivers for a single version | 53 |
| `probes/` | `vNNN-*.sh` — one-off readouts (diagnostics, symaddr, verify) | 35 |

## Where the live scripts are

- `scripts/linux/patch_v774.py` … `patch_v783.py`, `patch_persona.py`,
  `patch_amfi.py` — the storage line, applied in order by
  `scripts/storage-line.sh`. These stay in `scripts/linux/` because the runner
  resolves them by path.
- `scripts/linux/flash-boot.sh` — the only sanctioned flash entry point.
- `scripts/linux/build-xnu-kernel.sh`, `pack-boot.sh`, `build-firmware.sh` —
  the kernel/packaging helpers.

## A note on old references

Handoff documents under `docs/bringup/` were written while these scripts lived
in `scripts/linux/`, so their prose still names that path. The file moved; the
record of what it did did not change.

Version patches older than v774 are not re-applied anywhere: the kernel line is
rebuilt from `patches/` and `artifacts/<version>-kernel-line/`, so a version
patch here documents how a version was reached rather than how to reach it
again.
