#!/bin/bash
# 本机 Ubuntu 重建 v457prb（panic screen 探针）。
# 已验证成功：2026-11-28 22:06，boot.img md5 405475c439407f46f4ec7ce12a976bf6。
# panic screen 0xa2f bytes + stage1 蓝带 / stage2 洋红带。
set -o pipefail
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v457prb
# gitlocal/bin first: dtc + system clang 21 + xcrun shim; toolchain clang is a broken shim.
export PATH=/home/myth/.workbuddy/binaries/gitlocal/bin:/home/myth/.workbuddy/binaries/python/envs/default/bin:/usr/bin:/bin
# payload.py uses UNIXNU_TOOLCHAIN to pick the cctools strip (GNU strip rejects Mach-O);
# PATH stays gitlocal-first so the probe renderer compiles with system clang 21.
export UNIXNU_TOOLCHAIN=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/workspace/tmp/unixnu-toolchain
export BISON_PKGDATADIR=/home/myth/.workbuddy/binaries/gitlocal/root/usr/share/bison
export M4=/home/myth/.workbuddy/binaries/gitlocal/root/usr/bin/m4
export UNIXNU_UEFI=/home/myth/uefi-min
UX=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/src/unixnu-g0245d/unixnu-src
O=$UX/out/g0245d/ios-16.5-20F66/g0245d
mkdir -p "$V429_OUT"; cd "$UX" || exit 1

echo "=== 0) verify adapted probe tool in tree ==="
grep -q 'kernel-version specific' "$O/tree/scripts/patch-xnu-entry-probe.py" || { echo TOOL_NOT_ADAPTED; exit 1; }
echo "probe tool adapted OK"

echo "=== 1) set board.toml panic-screen mode ==="
python3 "$V365_DEV/docs/bringup/build-scripts/edit_board.py" panic

echo "=== 2) payload with panic screen injection ==="
rm -f "$O/logs/payload-patch.log"
./unixnu payload -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/payload.log" 2>&1
PRC=$?; echo "payload rc=$PRC"; tail -12 "$V429_OUT/payload.log"
[ "$PRC" = 0 ] || { echo PAYLOAD_FAILED; exit 1; }

echo "=== 3) verify probe injection ==="
PL=$O/logs/payload-patch.log
[ -f "$PL" ] || { echo NO_PATCH_LOG; exit 1; }
cat "$PL"
grep -q 'panic screen' "$PL" || { echo NO_PANIC_SCREEN_PATCH; exit 1; }
grep -q 'stage 1 blue bar' "$PL" && echo STAGE_BARS_OK || echo "stage bars note (nonfatal)"

echo "=== 4) restore clean board.toml (git checkout: edit_board.py regex damages [payload] fields) ==="
git -C "$V365_DEV" checkout -- board.toml
grep -q 'kernel_args' "$V365_DEV/board.toml" || { echo BOARD_TOML_DAMAGED; exit 1; }

echo "=== 5) pack ==="
P=$O/payload/payload.img
[ -f "$P" ] || { echo NO_PAYLOAD_IMG; exit 1; }
python3 "$V365_DEV/tools/pack_fd.py" --base /home/myth/g0245d-clean/assets/stock-boot-trimmed.img --fd /home/myth/g0245d-clean/assets/GOOD-fd-bootshim-v195.bin --ramdisk "$P" --out "$V429_OUT/boot.img" >"$V429_OUT/pack.log" 2>&1 || { echo PACK_FAILED; tail -20 "$V429_OUT/pack.log"; exit 1; }
cp "$P" "$V429_OUT/payload.img"; cp "$PL" "$V429_OUT/payload-patch.log"
(cd "$V429_OUT" && md5sum boot.img payload.img > MD5.txt)
echo "BUILD_DONE v457prb boot.img md5=$(md5sum "$V429_OUT/boot.img" | cut -d' ' -f1)"
