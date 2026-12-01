#!/bin/bash
# 本机 Ubuntu 构建 v506（v501 线）：跳过 skywalk_init —— 它在建 nexus/channel 线程时挂死。
#
# v505 照片（09:02:48）：
#   history: dlil_init -> v505 dlil in -> v505 dlil wait skipped
#            -> calling socketinit -> calling domaininit -> calling skywalk_init
#   stage: bsd_init: calling skywalk_init
# ⇒ dlil 的无限等待跳过成功，boot 又过了 socketinit / domaininit，停在 skywalk_init。
#
# skywalk_init 里依次调用 skmem_init / nexus_init / channel_init / netns_init /
# protons_init / flowidns_init …，这些都是建线程、建 zone 的重活，在没有可用中断的
# 情况下同样会永久等待。而 **skywalk 对"boot 到 launchd"不是必需的**（它只是
# 网络数据面的一条可选路径），所以本版直接跳过，并打一行探针。
#
# 若后续 launchd 起来后需要网络，再回来单独排查 skywalk。

XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v506
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/net/dlil.c: skip the thread-sync wait (idempotent) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'v506 skywalk skipped' not in s:
    OLD = '\t(void) skywalk_init();\n'
    NEW = ('\t/* g0245d v506: skywalk builds nexus/channel threads and wedges here\n'
           '\t * while the GIC delivers nothing; it is not needed to reach launchd. */\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v506 skywalk skipped"); }\n')
    if OLD not in s:
        raise SystemExit('skywalk_init call site not found')
    s = s.replace(OLD, NEW, 1)
    p.write_text(s)
print('v506 patch: %s' % ('applied' if 'v506 skywalk skipped' in s else 'MISSING'))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v506 skywalk skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/bsd_init.c" || { echo PATCH_NO_V506; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v506 \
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
for t in 'v506 skywalk skipped' 'v505 dlil wait skipped' 'v504 iovm skip'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V506; exit 1; }
echo "V506_BUILD_OK"
cat "$OUT/MD5.txt"
