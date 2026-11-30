#!/bin/bash
# 本机 Ubuntu 构建 v476（接续 v475）：修复 BootProgress 彩色诊断页接管。
# v475 有 boot-diag-fb=1、bind 代码也编进了内核，但照片仍是单色 DASH-v3。
# 根因两条：
#   1) g0245d_kva_live 定义于 arm_vm_init.c 且初始化 FALSE，全树从未置 TRUE，
#      v475 的 `diag_opt && g0245d_kva_live` 永不成立 → boot_progress_bind 从未被调用；
#   2) v475 在 bind 后用 boot_progress_display_owned 判断是否停画 DASH，但
#      boot_progress_bind() 并不置这个变量（只有 prepare_scanout 才置）→
#      即使绑定成功也会两个写者互相擦。
# v476：在 arm_vm_init() 末尾置 g0245d_kva_live=TRUE；kit 新增
# boot_progress_bound() 供 DASH 判断是否真正接管；DASH 增一行 N-8 显示
# opt/kva/bind/own/drawn 便于下一次照片判读。gate 串 "DASH-v4 boot-progress handoff"。
set -o pipefail
export V365_BASE=/home/myth
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v476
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

echo "=== 0a) install v476 sources into the active xnu tree ==="
SCRIPTS=$V365_DEV/docs/bringup/build-scripts/ubuntu
cp -f "$SCRIPTS/arm_init.c.v476-bpfix" "$O/tree/.cache/xnu-work/osfmk/arm/arm_init.c" || exit 1
cp -f "$SCRIPTS/arm_vm_init.c.v476-kvalive" "$O/tree/.cache/xnu-work/osfmk/arm64/arm_vm_init.c" || exit 1
# The runtime tree has its own copy of the kit (not a symlink to DEV).
cp -f "$V365_DEV/kits/g0245d/BootProgress.c" "$O/tree/kits/g0245d/BootProgress.c" || exit 1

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
# Kit source changed (boot_progress_bound): force a fresh archive too.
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
# Gate A: v476 handoff gate string (volatile literal, >4 bytes)
N=$(strings "$K" | grep -cF 'DASH-v4 boot-progress handoff' || true)
echo "  gate A v476 handoff string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_V476_GATE; exit 1; }
# Gate A2: boot arg opt-in must be in the kernel
N=$(strings "$K" | grep -cF 'boot-diag-fb' || true)
echo "  gate A2 boot-diag-fb string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_DIAG_ARG; exit 1; }
# Gate A3: new kit query symbol must be linked from the freshly built archive
NM="$UNIXNU_TOOLCHAIN/CommandLineTools/usr/bin/nm"
M=$("$NM" -g "$UK" 2>/dev/null | grep -cF '_boot_progress_bound' || true)
echo "  gate A3 boot_progress_bound symbol count = $M"
[ "$M" -ge 1 ] || { echo GATE_FAIL_NO_BOUND_SYMBOL; exit 1; }
# Gate B: boot-progress instrumentation still present
for p in 'PE initialized' 'arm_vm_init enter' 'load_init_program enter'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate B [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_BOOT_PROGRESS; exit 1; }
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
echo "BUILD_DONE v476 boot.img md5=$(md5sum "$V429_OUT/boot.img" | cut -d' ' -f1) FAT_kernel=$KSZ"
