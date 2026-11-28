#!/bin/bash
# 本机 Ubuntu 重建 v456bp（boot-progress 基线内核）。
# 已验证成功：2026-11-28 22:04，boot.img md5 ffbbe68cf007de4150f12824ad395241。
# 注意：本脚本已把 payload 步骤合并进来（早期版本 payload 用 PATH=/usr/bin:/bin 缺 dtc，
# 曾靠 finish-v456bp-local.sh 补救；这里直接用完整 PATH 一次跑通）。
set -o pipefail
export V365_BASE=/home/myth
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v456bp
export G0245D_LAUNCHD=/home/myth/g0245d-assets/ios-16.5-20F66/sbin/launchd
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

echo "=== 0) force recompile boot_progress instrumentation ==="
for n in arm_init startup bsd_init kern_exec kern_exit video_console; do
  find "$OBJ" -name "$n.o" -type f -print -delete 2>/dev/null
done
rm -f "$UK" "$OBJ/.boot-progress-mode" "$O/tree/build/boot-progress/libBootProgress.a"

echo "=== 1) build kernel ==="
./unixnu build kernel -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" >"$V429_OUT/kernel-build.log" 2>&1
RC=$?
echo "build kernel rc=$RC"
if [ ! -f "$UK" ]; then echo NO_KERNEL; tail -60 "$V429_OUT/kernel-build.log"; exit 1; fi
grep -n -iE 'error:|undefined|failed' "$V429_OUT/kernel-build.log" | tail -20
stat -c 'kernel: %s bytes' "$UK"
cat "$OBJ/.boot-progress-mode" 2>/dev/null; echo

echo "=== 2) prelink ==="
./unixnu prelink --skip-prelink -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/prelink.log" 2>&1 || { echo PRELINK_FAILED; tail -20 "$V429_OUT/prelink.log"; exit 1; }
K=$O/kernel/kernel.macho

echo "=== 3) instrumentation gates (all must be 1) ==="
for p in 'PE initialized' 'arm_vm_init enter' 'arm_vm_init returned' 'vfs_mountroot enter' 'load_init_program enter' 'monitor continuous'; do
  N=$(strings "$K" | grep -cF "$p" || true); echo "  [$N] $p"
done

echo "=== 4) payload (full PATH: gitlocal/bin has dtc + cctools strip via UNIXNU_TOOLCHAIN) ==="
./unixnu payload -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/payload.log" 2>&1
PRC=$?; echo "payload rc=$PRC"; tail -12 "$V429_OUT/payload.log"
[ "$PRC" = 0 ] || exit 1
P=$O/payload/payload.img
[ -f "$P" ] || { echo NO_PAYLOAD; exit 1; }

echo "=== 5) pack ==="
python3 "$V365_DEV/tools/pack_fd.py" --base /home/myth/g0245d-clean/assets/stock-boot-trimmed.img --fd /home/myth/g0245d-clean/assets/GOOD-fd-bootshim-v195.bin --ramdisk "$P" --out "$V429_OUT/boot.img" >"$V429_OUT/pack.log" 2>&1 || { echo PACK_FAILED; tail -20 "$V429_OUT/pack.log"; exit 1; }
cp "$K" "$V429_OUT/kernel.macho"; cp "$P" "$V429_OUT/payload.img"
(cd "$V429_OUT" && md5sum boot.img kernel.macho payload.img > MD5.txt)
echo "BUILD_DONE v456bp boot.img md5=$(md5sum "$V429_OUT/boot.img" | cut -d' ' -f1)"
grep -ao 'boot-progress=[0-9]' "$P" | head -2
