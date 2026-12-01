#!/bin/bash
# 本机 Ubuntu 构建 v502（v501 线）：把 mbinit() 摊开，定位 6 秒停摆在内部哪一步。
#
# v501 的照片显示 boot 停在 `bsd_init: calling mbinit`，比 v488 的 exec 更早。
# 面板这版已是"每条 stage 自己重绘"，所以 7s 之后没有新行 = 真的卡在 mbinit() 里。
#
# mbinit 里有两处会**永久睡死**的地方（源码注释自己写着）：
#   freelist_populate(m_class(MC_BIGCL), initmcl, M_WAIT)   <- 集群池填充
#   mcache_create_ext(..., MCR_SLEEP)                       <- 每个 class 的缓存
# 这两处只要内存不够就 thread_block，而本机没有可用中断 ⇒ 永远醒不过来。
#
# 本版只加观测（不改逻辑）：在 mbinit 的 7 个关键点插 boot_progress_stage，
# 面板历史 10 行足够把"最后停在哪一步"留在屏幕上。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v502

echo "=== 0) patch bsd/kern/uipc_mbuf.c: mbinit stage probes (idempotent) ==="
python3 - "$XW/bsd/kern/uipc_mbuf.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

HDR = ('/* g0245d v502: mbinit() observability.  The panel is the only console on\n'
       ' * this board (v480 quiet), so every step that can sleep gets a stage row. */\n'
       'extern void boot_progress_stage(const char *text);\n')
if 'g0245d v502' not in s:
    # The definition is `__private_extern__ void\nmbinit(void)`; splicing in front
    # of "mbinit(void)" puts the extern between the return type and the name and
    # breaks the build (same class of bug as v483).  Anchor on the whole prefix.
    anchor = '__private_extern__ void\nmbinit(void)\n{'
    if anchor not in s:
        raise SystemExit('mbinit anchor missing')
    s = s.replace(anchor, HDR + '\n__private_extern__ void\nmbinit(void)\n{', 1)

STEPS = [
    ('\tg0245d_trace("v261 mbi rand enter");\n', 'mbi enter'),
    ('\tg0245d_trace("v261 mbi table done");\n', 'mbi table ok'),
    ('\tg0245d_trace("v261 mbi slab done");\n', 'mbi slab ok'),
    ('\tg0245d_trace_u("v266 mbi mcl_pages", (unsigned int)mcl_pages);\n', 'mbi pages ok'),
    ('\tg0245d_trace("v266 mbi populate enter");\n', 'mbi pop in'),
    ('\tg0245d_trace("v266 mbi populate done");\n', 'mbi pop ok'),
    ('\tmbuf_dump_buf = zalloc_permanent(MBUF_DUMP_BUF_SIZE, ZALIGN_NONE);\n', 'mbi done'),
]
added = 0
for anchor, tag in STEPS:
    probe = '\tboot_progress_stage("v502 %s");\n' % tag
    if probe in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe, 1)
    added += 1
p.write_text(s)
print('mbinit probes added: %d (present: %d)' % (added, sum(1 for _, t in STEPS if ('v502 %s' % t) in s)))
PYEOF
grep -c 'v502 mbi' "$XW/bsd/kern/uipc_mbuf.c" || { echo PATCH_NO_V502; exit 1; }

echo "=== 1) build via the v501 package script (VERSION/OUT overridden) ==="
G0245D_VER=v502 \
G0245D_OUT="$OUT" \
G0245D_UX=/home/myth/g0245d-clean/UniXNU-runtime \
G0245D_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios \
G0245D_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common \
bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate: the seven mbinit stage strings must be in the kernel ==="
K=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
fail=0
for t in 'v502 mbi enter' 'v502 mbi table ok' 'v502 mbi slab ok' 'v502 mbi pages ok' \
         'v502 mbi pop in' 'v502 mbi pop ok' 'v502 mbi done'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V502; exit 1; }
echo "V502_BUILD_OK"
cat "$OUT/MD5.txt"
