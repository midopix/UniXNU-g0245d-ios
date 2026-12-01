#!/bin/bash
# 本机 Ubuntu 构建 v503（v501 线）：把 mbinit 里 "pages ok → pop in" 这段再切细。
#
# v502 照片（08:42:37）：
#   stage: v502 mbi pages ok
#   历史：mbi enter → table ok → slab ok → pages ok（之后就没了）
# 也就是卡在
#   paddr 选择 → IOMapperIOVMAlloc(mcl_pages) → initmcl 钳位 → lck_mtx_lock(mbuf_mlock)
# 这四步之间。其中最可疑的是 IOMapperIOVMAlloc —— 它会进 I/O Bus mapper，
# 在没有中断的情况下只要需要等待就永久睡死。
#
# 本版插 4 个探针把这段切开：
#   v503 mbi paddr ok  （物理页表就位）
#   v503 mbi iovm in   （即将进 IOMapperIOVMAlloc）
#   v503 mbi iovm ok   （IOVM 分配返回）
#   v503 mbi locked    （mbuf_mlock 拿到）
# 有了这四行，停点只剩两种：iovm in→ok 之间 = IOMMU 分配；locked 之后 = populate。

XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v503

echo "=== 0) patch bsd/kern/uipc_mbuf.c: mbinit stage probes (idempotent) ==="
python3 - "$XW/bsd/kern/uipc_mbuf.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

STEPS = [
    ('\tg0245d_trace("v266 mbi paddr done");\n', 'paddr ok', 'after'),
    ('\tmcl_paddr_base = IOMapperIOVMAlloc(mcl_pages);\n', 'iovm in', 'before'),
    ('\tmcl_paddr_base = IOMapperIOVMAlloc(mcl_pages);\n', 'iovm ok', 'after'),
    ('\tlck_mtx_lock(mbuf_mlock);\n\n\t/*\n\t * For classes with non-zero minimum limits', 'locked', 'after'),
]
added = 0
for anchor, tag, pos in STEPS:
    probe = '\tboot_progress_stage("v503 %s");\n' % tag
    if probe in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for %s' % tag)
    if pos == 'before':
        s = s.replace(anchor, probe + anchor, 1)
    elif tag == 'locked':
        s = s.replace(anchor, '\tlck_mtx_lock(mbuf_mlock);\n' + probe + '\n\t/*\n\t * For classes with non-zero minimum limits', 1)
    else:
        s = s.replace(anchor, anchor + probe, 1)
    added += 1
p.write_text(s)
print('v503 probes added: %d (present: %d)' % (added, sum(1 for _, t, _ in STEPS if ('v503 %s' % t) in s)))
PYEOF
/home/myth/.workbuddy/binaries/python/envs/default/bin/python3 -c 'import sys; sys.exit(0 if "v503 paddr ok" in open(sys.argv[1]).read() else 1)' "$XW/bsd/kern/uipc_mbuf.c" || { echo PATCH_NO_V503; exit 1; }

echo "=== 1) build via the v501 package script (VERSION/OUT overridden) ==="
G0245D_VER=v503 \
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
for t in 'v503 paddr ok' 'v503 iovm in' 'v503 iovm ok' 'v503 locked'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V503; exit 1; }
echo "V503_BUILD_OK"
cat "$OUT/MD5.txt"
