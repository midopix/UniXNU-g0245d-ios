#!/bin/bash
# 本机 Ubuntu 构建 v507（v501 线）：跳过 IOFindBSDRoot 里等 gIOBSD 的 3 秒等待。
#
# v506 照片（09:09:20 / 09:09:26）—— 一次跨了一大截：
#   skywalk 跳过 -> necp/netagent/memorystatus -> sysctl_mib_init
#   -> bsd_autoconf（loopattach / ether_family_init / net_init_run / inittodr）
#   -> setconf -> v482 ir in -> fbr1 svc -> fbr2 iobsd wait  ← 停在这里
# 也就是回到了 v483 当年的位置，而且是踩着一路修掉阻塞点走到的。
#
# 停点：IOService::waitForMatchingService(matching, 3s)。它靠定时器超时返回，
# 当前一个中断都没有 ⇒ 永不返回。这个等待只是"等文件系统 kext 注册"的礼貌等待，
# 而本项目从内存盘启动（rd=md0 分支），并不需要这个 service。
#
# 本版：不等待，service 置 NULL 直接往下走（后续 setRootMedia 也接受 NULL）。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v507
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/net/dlil.c: skip the thread-sync wait (idempotent) ==="
"$PY" - "$XW/iokit/bsddev/IOKitBSDInit.cpp" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d v507' not in s:
    OLD = ('\tif ((service = IOService::waitForMatchingService(matching, 3ULL * kSecondScale))) {\n'
           '\t\tOSSafeReleaseNULL(service);\n'
           '\t\t{ extern void g0245d_trace(const char *);\n'
           '\t\t  g0245d_trace("v281 fbr iobsd got"); }\n'
           '\t} else {\n'
           '\t\tIOLog("!BSD\\n");\n'
           '\t\t{ extern void g0245d_trace(const char *);\n'
           '\t\t  g0245d_trace("v281 fbr iobsd tmo"); }\n'
           '\t}\n')
    NEW = ('\t/* g0245d v507: waitForMatchingService(3s) needs a timer interrupt to\n'
           '\t * time out, and this board has none -> the wait never returns.  It is\n'
           '\t * only a courtesy wait for filesystem kexts; the path below mounts the\n'
           '\t * ramdisk (rd=md0), so proceed without the IOBSD resource. */\n'
           '\tservice = NULL;\n'
           '\t{ extern void g0245d_trace(const char *);\n'
           '\t  g0245d_trace("v507 iobsd skip"); }\n')
    if OLD not in s:
        raise SystemExit('waitForMatchingService block not in expected shape')
    s = s.replace(OLD, NEW, 1)
    p.write_text(s)
print('v507 patch: %s' % ('applied' if 'g0245d v507' in s else 'MISSING'))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v507 iobsd skip" in open(sys.argv[1]).read() else 1)' \
    "$XW/iokit/bsddev/IOKitBSDInit.cpp" || { echo PATCH_NO_V507; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v507 \
G0245D_OUT="$OUT" \
G0245D_UX=/home/myth/g0245d-clean/UniXNU-runtime \
G0245D_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios \
G0245D_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common \
bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
fail=0
for t in 'v507 iobsd skip' 'v506 skywalk skipped' 'v504 iovm skip'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V507; exit 1; }
echo "V507_BUILD_OK"
cat "$OUT/MD5.txt"
