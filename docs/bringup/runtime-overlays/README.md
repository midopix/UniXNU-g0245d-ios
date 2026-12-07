# Runtime overlays — local fixes in $HOME/g0245d-clean/UniXNU-runtime

These are patches of local modifications we made to the UniXNU runtime tree
(`$HOME/g0245d-clean/UniXNU-runtime`, a clone of UniXNU/UniXNU). The runtime
repo has no push access (it is the upstream), so the fixes are recorded here.

Apply with `git apply <patch>` from the runtime tree root.

## build-xnu-4k-baseline-boot-progress.patch
Two fixes, both needed to make the official boot-progress component actually
compile into the G0245D kernel (v455bp/v456bp work):

1. **UFS interlock relaxation** — G0245D is an eMMC/NonShengUfs board, so the
   strict `XNU_NATIVE_UFS` interlock that gates `XNU_BOOT_PROGRESS` was relaxed,
   following the sirius board baseline.
2. **CFLAGS delivery fix** — the baseline script passed
   `-DXNU_BOOT_PROGRESS=$BOOT_PROGRESS` via `CFLAGS_EXTRA="$EXTRA_CFLAGS"`,
   but the XNU makefiles never consume `CFLAGS_EXTRA`. Every personality macro
   in the script uses the `<obj>.o_CFLAGS_ADD=` make-override channel instead.
   `-DXNU_BOOT_PROGRESS=1` is now appended to the existing
   `bsd_init.o_CFLAGS_ADD` / `kern_exec.o_CFLAGS_ADD` / `startup.o_CFLAGS_ADD`
   definitions and added for `arm_init.o`, `kern_exit.o`, `video_console.o`.
   Without this the boot_progress call sites compile to `((void)0)` empty
   macros even with `CONFIG_XNU_BOOT_PROGRESS=y` in .config.

Also note: after changing CFLAGS, delete the previously compiled objects of the
affected files — make does not track CFLAGS changes, so incremental builds
silently reuse objects compiled with `XNU_BOOT_PROGRESS=0`.

## patch-xnu-entry-probe-g0245d-mmu-adapt.patch
The official `patch-xnu-entry-probe.py` hard-codes the SCTLR→ISB→MOV→CPACR
entry sequence at offsets +0x20/+0x24. On iOS 16.5 / XNU 8796 (G0245D), a
TTBR/TCR page-table setup block is inserted between SCTLR and the
MOV/CPACR pair, shifting them to +0x68/+0x6c, so the tool rejected the kernel
with `Require one verified SCTLR/ISB/CPACR entry sequence`. The patch widens
the MOV/CPACR search to a bounded window while keeping all strict checks
(`msr SCTLR_EL1, x0` is unique in the kernel, instructions verified).

Verified on the v456bp kernel: stage-3 (MMU-off) probe, stage-4
(`--reset-before/--reset-after _arm_vm_init --in _arm_init`) probe and
`--panic-screen` all apply; panic screen together with any reset cave exceeds
the padding (use panic screen alone with `--no-reset`).

## payload-strip-best-effort-v414.patch
`payload.py` unconditionally stripped the staged kernel; for a fully
prelinked candidate cctools strip rejects the layout. Make strip best-effort
and keep the kernel intact (v414-era fix).

## components-toml-nativeufs8996-output-path.patch
NativeUfs8996 component output dir rename
`build/nativeufs8996` → `build/native-ufs-8996` (v413-era fix).

## linux-build-compat.patch
The three fixes without which `./unixnu build kernel` cannot finish on a Linux
host (`scripts/linux/prepare-xnu.py` rewrites the XNU tools, `unixnu` drives
them):

1. **`O_EXLOCK` → `flock(2)`** in `SETUP/json_compilation_db/json_compilation_db.c`.
   `O_EXLOCK` is BSD-only and absent from glibc; dropping it outright makes
   parallel make interleave and corrupt `compile_commands.json`, so the
   exclusive-lock semantics are preserved with `flock(dstfd, LOCK_EX)`.
2. **`records` mode** in `prepare-xnu.py` plus its call from `kernel.py`.
   The bootstrap pass leaves `compile_commands.json`; the archive builders
   replay single compile records, so `records` writes the six
   `.o.json` / `.cpo.json` files (`IOPlatformExpert.cpo.json`, `startup.o.json`,
   `kern_exec.o.json`, `bsd_init.o.json`, `vfs_conf.o.json`,
   `prng_random.o.json`) from the database. `command` strings are split with
   `shlex.split` into `arguments`, and records without `-o` get
   `-o <basename>.o` appended.
3. **Board kit retention** in `components.py`. The board's own kit
   (`board.toml` `[board].kit = "g0245d"`) lives in this repository and is not
   a catalog component; `tree.py` links it as `tree/kits/g0245d`, so the
   resolver has to keep it or `build-boot-progress.py` loses `kits/g0245d/`.

Result on this tree: `./unixnu build kernel` links
`mach.development.bcm2837.unstripped`, and
`./unixnu build prelink --ipsw <20F66>` produces a 55,984,128-byte
`kernel/kernel.macho`
(sha256 `de100ca01f151edced3cf4150435cd38c07bdcdd3a5f005543f66f81cc7f9106`).

## Probe images produced with these overlays (not committed, 56 MB each)

| image | md5 | purpose |
|---|---|---|
| v456bp | `c04936e276c0969eede5e0b1c2a97a47` | boot-progress instrumented kernel (flashed 20:04:07) |
| v457prb | `1d5603b425acafc80af09d4021fdd996` | panic screen (`--no-reset --panic-screen`) |
| v458prb | `f85b63fb0490ad11f04bee77f22860cd` | stage-4 reset probe after `_arm_vm_init` |
