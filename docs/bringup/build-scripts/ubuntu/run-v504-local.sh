#!/bin/bash
# 本机 Ubuntu 构建 v504（v501 线）：跳过 IOMapperIOVMAlloc —— 实测它把 boot 挂死。
#
# v503 照片（08:48:53）：
#   stage: pid=0 kernel_task v503 iovm in
#   v503 iovm ok 从未出现 ⇒ 卡在 IOMapperIOVMAlloc(mcl_pages) 这一个调用里
#
# 源码注释原来写着 "IOMapperIOVMAlloc() returns 0 without a mapper"，
# 实测不成立：这台机器上没有 start 过的 IOMapper，调用会阻塞等待，
# 而当前没有可用中断 ⇒ 永远不返回。
#
# 上面其实已经走过静态物理表分支（mcl_pages<=2048 → mcl_paddr = 静态数组），
# 写入路径用 mcl_paddr_base != 0 做守卫，所以这里可以完全不碰 mapper。
#
# 本版改动：静态表可用时 mcl_paddr_base 直接置 0（打 v504 iovm skip），
# 只有静态表不可用时才去调 IOMapperIOVMAlloc。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v504
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/kern/uipc_mbuf.c: skip IOMapperIOVMAlloc (idempotent) ==="
"$PY" - "$XW/bsd/kern/uipc_mbuf.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

OLD = ('\tboot_progress_stage("v503 iovm in");\n'
       '\tmcl_paddr_base = IOMapperIOVMAlloc(mcl_pages);\n'
       '\tboot_progress_stage("v503 iovm ok");\n')
NEW = ('\t/* g0245d v504: IOMapperIOVMAlloc() blocks forever on this board --\n'
       '\t * there is no started IOMapper and no interrupts to time the wait\n'
       '\t * out.  The static paddr table above already covers us (writes are\n'
       '\t * guarded by mcl_paddr_base != 0), so skip the mapper on that path. */\n'
       '\tif (mcl_paddr != NULL) {\n'
       '\t\tmcl_paddr_base = 0;\n'
       '\t\tboot_progress_stage("v504 iovm skip");\n'
       '\t} else {\n'
       '\t\tboot_progress_stage("v503 iovm in");\n'
       '\t\tmcl_paddr_base = IOMapperIOVMAlloc(mcl_pages);\n'
       '\t\tboot_progress_stage("v503 iovm ok");\n'
       '\t}\n')

if 'g0245d v504' not in s:
    if OLD not in s:
        raise SystemExit('IOMapperIOVMAlloc call site not in expected shape')
    s = s.replace(OLD, NEW, 1)
    p.write_text(s)
print('v504 patch: %s' % ('applied' if 'g0245d v504' in s else 'MISSING'))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v504 iovm skip" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/uipc_mbuf.c" || { echo PATCH_NO_V504; exit 1; }

echo "=== 1) build via the v501 package script (VERSION/OUT overridden) ==="
G0245D_VER=v504 \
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
for t in 'v504 iovm skip' 'v503 locked'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V504; exit 1; }
echo "V504_BUILD_OK"
cat "$OUT/MD5.txt"
