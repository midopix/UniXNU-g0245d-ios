#!/bin/bash
# 本机 Ubuntu 构建 v508（v501 线）：让 IOSecureBSDRoot() 直接返回。
#
# v507 照片（09:14:00）—— mountroot 全通了：
#   fbr4 str ok -> fbr5 chosen -> fbr6 pool -> fbr7 pool ok -> fbr8 copy
#   -> fbr9 mdev -> fbr10 md0 -> fbr11 exit -> v482 ir out OK
#   -> vfs_mountroot -> "vfs_mountroot mounted; authentication pending"
# 停在 vfs_mountroot 返回之后的第一句：IOSecureBSDRoot(rootdevice)。
#
# 它的实现（iokit/bsddev/IOKitBSDInit.cpp:88771）是：
#   pe = IOService::waitForMatchingService(matching, 30ULL * kSecondScale);
#   assert(pe);
# 又是一个靠定时器超时的等待 ⇒ 没有中断就永久睡死。而且万一它返回
# kIOReturnNotPrivileged，还会调 mdevremoveall() 把我们的 md0 拆掉。
#
# 本版：函数开头直接 return，打一行探针。secure-root 策略对 bring-up 不是必需。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v508
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/net/dlil.c: skip the thread-sync wait (idempotent) ==="
"$PY" - "$XW/iokit/bsddev/IOKitBSDInit.cpp" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d v508' not in s:
    ANCHOR = 'IOSecureBSDRoot(const char * rootName)\n{\n'
    if ANCHOR not in s:
        raise SystemExit('IOSecureBSDRoot anchor missing')
    BODY = ('\t/* g0245d v508: the 30 s waitForMatchingService below needs a timer\n'
            '\t * interrupt, which this board does not deliver yet, so it never\n'
            '\t * returns.  Worse, a kIOReturnNotPrivileged result would call\n'
            '\t * mdevremoveall() and tear down our md0 ramdisk.  Secure-root\n'
            '\t * policy is not needed for bring-up: return immediately. */\n'
            '\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("v508 secure-root skipped"); }\n'
            '\treturn;\n')
    s = s.replace(ANCHOR, ANCHOR + BODY, 1)
    p.write_text(s)
print('v508 patch: %s' % ('applied' if 'g0245d v508' in s else 'MISSING'))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v508 secure-root skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/iokit/bsddev/IOKitBSDInit.cpp" || { echo PATCH_NO_V508; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v508 \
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
for t in 'v508 secure-root skipped' 'v507 iobsd skip' 'v504 iovm skip'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V508; exit 1; }
echo "V508_BUILD_OK"
cat "$OUT/MD5.txt"
