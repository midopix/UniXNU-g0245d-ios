#!/bin/bash
# 本机 Ubuntu 构建 v482：修 v481 探针不显示的错。
# v481 用 printf 插 IOFindBSDRoot 探针，照片上面板一条都没有 —— 因为
# bsd/kern/bsd_init.c 里只有 bsd_init_kprintf 走向面板：
#   #define bsd_init_kprintf(x,...) do { g0245d_trace_lit("bsd " x);
#                                    boot_progress_stage("bsd_init: " x); } while(0)
# 源码注释原话是 "boot_progress_stage(), which our console cannot see"，
# 也就是 bsd 的 printf 根本不上面板。该宏丢弃格式化参数，所以探针只能用纯字面量，
# 用三态区分：in / out ERR / out OK。
# gate 串 "DASH-v10 stage hook probes"。
set -o pipefail
export V365_BASE=/home/myth
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v482
export UNIXNU_TOOLCHAIN=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/workspace/tmp/unixnu-toolchain
export PATH="$UNIXNU_TOOLCHAIN/CommandLineTools/usr/bin:$UNIXNU_TOOLCHAIN/bin:/home/myth/.workbuddy/binaries/gitlocal/bin:/home/myth/.workbuddy/binaries/python/envs/default/bin:$PATH"
export BISON_PKGDATADIR=/home/myth/.workbuddy/binaries/gitlocal/root/usr/share/bison
export M4=/home/myth/.workbuddy/binaries/gitlocal/root/usr/bin/m4
export XNU_BOOT_PROGRESS=1
UX=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/src/unixnu-g0245d/unixnu-src
O=$UX/out/g0245d/ios-16.5-20F66/g0245d
OBJ=$O/tree/build/xnu/ios-obj/DEVELOPMENT_ARM64_BCM2837
mkdir -p "$V429_OUT"; cd "$UX" || exit 1
UK=$OBJ/mach.development.bcm2837.unstripped
K=$O/kernel/kernel.macho
P=$O/payload/payload.img
MC=/home/myth/.workbuddy/binaries/gitlocal/bin/mcopy

echo "=== 0a) install v482 sources into the active xnu tree ==="
SCRIPTS=$V365_DEV/docs/bringup/build-scripts/ubuntu
cp -f "$SCRIPTS/arm_init.c.v482-stagehook" "$O/tree/.cache/xnu-work/osfmk/arm/arm_init.c" || exit 1
cp -f "$SCRIPTS/arm_vm_init.c.v482-orig" "$O/tree/.cache/xnu-work/osfmk/arm64/arm_vm_init.c" || exit 1
# The runtime tree has its own copy of the kit (not a symlink to DEV).
cp -f "$V365_DEV/kits/g0245d/BootProgress.c" "$O/tree/kits/g0245d/BootProgress.c" || exit 1
# v479: the display writer itself changed too; sync the header into the runtime tree.
cp -f "$V365_DEV/kits/g0245d/BootProgressDisplay.h" "$O/tree/kits/g0245d/BootProgressDisplay.h" || exit 1

echo "=== 0a2) patch bsd_init.c: IOFindBSDRoot probes via bsd_init_kprintf (idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

# 先清掉 v481 那两条 printf 探针（它们永远画不到面板上）
s = s.replace('\tprintf("v481 ir in dev=%s\\n", rootdevice);\n', '')
s = s.replace('\tprintf("v481 ir out err=%d rootdev=0x%x dev=%s\\n", err, (unsigned)rootdev, rootdevice);\n', '')

needle = "\terr = IOFindBSDRoot(rootdevice, sizeof(rootdevice), &rootdev, &flags);\n"
if needle not in s:
    raise SystemExit('IOFindBSDRoot call site not found in bsd_init.c')

if 'v482 ir in' not in s:
    rep = ('\tbsd_init_kprintf("v482 ir in\\n");\n'
           + needle +
           '\tif (err) { bsd_init_kprintf("v482 ir out ERR\\n"); }\n'
           '\telse { bsd_init_kprintf("v482 ir out OK\\n"); }\n')
    s = s.replace(needle, rep, 1)
    p.write_text(s)
    print('patched setconf(): v482 ir in / out ERR / out OK (bsd_init_kprintf)')
else:
    p.write_text(s)
    print('bsd_init.c already patched for v482')
PYEOF

echo "=== 0b) enable boot-diag-fb in board.toml (build-time only) ==="
python3 - <<'PY'
from pathlib import Path
import os
p = Path(os.environ['V365_DEV']) / 'board.toml'
s = p.read_text()
if 'boot-diag-fb' not in s:
    needle = '"boot-progress=2"]'
    if needle not in s:
        raise SystemExit('board.toml kernel_args pattern not found')
    s = s.replace(needle, '"boot-progress=2", "boot-diag-fb=1"]', 1)
    p.write_text(s)
print('kernel_args:', [l for l in s.splitlines() if 'kernel_args' in l][0].strip())
PY

echo "=== 0c) force recompile touched .o, KEEP OBJ tree ==="
# NEVER rm -rf OBJ: unixnu skips the component/boot-progress prepare steps when
# OBJ is absent, which silently drops XNU_BOOT_PROGRESS=1 and all component flags.
for n in arm_init arm_vm_init startup bsd_init kern_exec kern_exit video_console pmap sleh corecrypto_sha2; do
  find "$OBJ" -name "$n.o" -type f -print -delete 2>/dev/null
done
# Kit source and display header changed: force a fresh archive too.
rm -f "$O/tree/build/boot-progress/BootProgress.o" "$O/tree/build/boot-progress/libBootProgress.a"
rm -f "$UK" "$OBJ/.boot-progress-mode"

echo "=== 1) build kernel ==="
./unixnu build kernel -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" >"$V429_OUT/kernel-build.log" 2>&1
RC=$?
echo "build kernel rc=$RC"
if [ ! -f "$UK" ]; then echo NO_KERNEL; tail -80 "$V429_OUT/kernel-build.log"; exit 1; fi
grep -n -iE 'error:|undefined|failed' "$V429_OUT/kernel-build.log" | tail -20

echo "=== 2) prelink ==="
./unixnu prelink --skip-prelink -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/prelink.log" 2>&1 || { echo PRELINK_FAILED; tail -20 "$V429_OUT/prelink.log"; exit 1; }

echo "=== 3) HARD GATES ==="
# Gate A: v482 stage-hook gate string (volatile literal, >4 bytes)
N=$(strings "$K" | grep -cF 'DASH-v10 stage hook probes' || true)
echo "  gate A v482 handoff string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_V482_GATE; exit 1; }
# Gate A2: boot arg opt-in must be in the kernel
N=$(strings "$K" | grep -cF 'boot-diag-fb' || true)
echo "  gate A2 boot-diag-fb string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_DIAG_ARG; exit 1; }
# Gate A3: new kit symbols must be linked from the freshly built archive
NM="$UNIXNU_TOOLCHAIN/CommandLineTools/usr/bin/nm"
for sym in _boot_progress_bound _boot_progress_bind_identity _boot_progress_bind_identity_ex _boot_progress_bind_result; do
  M=$("$NM" -g "$UK" 2>/dev/null | grep -cF "$sym" || true)
  echo "  gate A3 $sym symbol count = $M"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_KIT_SYMBOL; exit 1; }
done
# Gate B: boot-progress instrumentation still present
for p in 'PE initialized' 'arm_vm_init enter' 'load_init_program enter'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate B [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_BOOT_PROGRESS; exit 1; }
done
# Gate C: v482 stage-hook probes must be linked in
for p in 'v482 ir in' 'v482 ir out ERR' 'v482 ir out OK'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate C [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_IOFIND_PROBE; exit 1; }
done

echo "=== 4) payload (full PATH; cctools strip via UNIXNU_TOOLCHAIN) ==="
./unixnu payload -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/payload.log" 2>&1
PRC=$?; echo "payload rc=$PRC"; tail -12 "$V429_OUT/payload.log"
[ "$PRC" = 0 ] || exit 1
grep -q 'staged kernel stripped to' "$V429_OUT/payload.log" || { echo GATE_FAIL_NOT_STRIPPED; exit 1; }

echo "=== 5) FAT kernel size gate (<17MB) ==="
rm -f /tmp/kchk-dash.macho
"$MC" -n -i "$P" ::/EFI/UniXNU/Payloads/kernel.macho /tmp/kchk-dash.macho || { echo FAT_EXTRACT_FAILED; exit 1; }
KSZ=$(stat -c%s /tmp/kchk-dash.macho)
echo "  FAT kernel = $KSZ bytes"
[ "$KSZ" -lt 17000000 ] || { echo GATE_KERNEL_TOO_BIG; exit 1; }

echo "=== 6) unixnu.toml readable gate ==="
rm -f /tmp/chk-dash.toml
"$MC" -n -i "$P" ::/EFI/UniXNU/unixnu.toml /tmp/chk-dash.toml || { echo TOML_EXTRACT_FAILED; exit 1; }
grep -c 'entry' /tmp/chk-dash.toml

echo "=== 7) pack ==="
python3 "$V365_DEV/tools/pack_fd.py" --base /home/myth/g0245d-clean/assets/stock-boot-trimmed.img --fd /home/myth/g0245d-clean/assets/GOOD-fd-bootshim-v195.bin --ramdisk "$P" --out "$V429_OUT/boot.img" >"$V429_OUT/pack.log" 2>&1 || { echo PACK_FAILED; tail -20 "$V429_OUT/pack.log"; exit 1; }
cp "$K" "$V429_OUT/kernel.macho"; cp "$P" "$V429_OUT/payload.img"
(cd "$V429_OUT" && md5sum boot.img kernel.macho payload.img > MD5.txt)
echo "=== restore board.toml (boot-diag-fb is build-time only) ==="
git -C "$V365_DEV" checkout -- board.toml
echo "BUILD_DONE v482 boot.img md5=$(md5sum "$V429_OUT/boot.img" | cut -d' ' -f1) FAT_kernel=$KSZ"
