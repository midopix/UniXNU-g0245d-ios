#!/bin/bash
# 本机 Ubuntu 构建 v514（v501 线）：定位 vm_pageout() 内部卡点。
#
# v513 照片（09:58:51）：无任何 v513 探针，连 "v513 ast bsdinit fire" 都没出。
# stage 停在 "v512 post freedelayed"（vm_free_delayed_pages 已返回）。
# 之后就是 vm_pageout() NOTREACHED daemon。
#
# v512 的 "v512 enter pageout" 探针插在 vm_pageout() 之后——永远不会打，
# 是脚本设计错误。本版修正：把探针插到调用点之前，并深入 vm_pageout 内部：
#   v514 call pageout        = 即将调用 vm_pageout()
#   v514 pgout entry         = 进入 vm_pageout()
#   v514 pgout pre scan      = 即将 vm_pageout_scan()
#   v514 pgout post scan     = vm_pageout_scan() 返回
#   v514 pgout pre block     = 即将 thread_block() 让核成 daemon
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v514
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch vm_pageout probes (idempotent) ==="
"$PY" - "$XW/osfmk/kern/startup.c" "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

# startup.c: 调用点之前
p = Path(sys.argv[1]); s = p.read_text()
tag = 'v514 call pageout'
if tag not in s:
    anchor = '\tvm_pageout();\n'
    if anchor not in s:
        raise SystemExit('startup anchor missing')
    s = s.replace(anchor, probe(tag) + anchor, 1)
p.write_text(s)

# vm_pageout.c: 入口 + scan 前后 + block 前
p = Path(sys.argv[2]); s = p.read_text()
STEPS = [
    ('vm_pageout(void)\n{\n\tthread_t        self = current_thread();\n', 'v514 pgout entry', 'after'),
    ('\tvm_pageout_scan();\n', 'v514 pgout pre scan', 'before'),
    ('\tassert_wait((event_t) &vm_page_free_wanted, THREAD_UNINT);\n', 'v514 pgout post scan', 'before'),
    ('\tthread_block((thread_continue_t)vm_pageout_continue);\n', 'v514 pgout pre block', 'before'),
]
for anchor, tag, where in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('vm_pageout anchor missing for %s' % tag)
    if where == 'before':
        s = s.replace(anchor, probe(tag) + anchor, 1)
    else:
        s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v514 patched')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v514 pgout pre block" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V514; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v514 \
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
for t in 'v514 call pageout' 'v514 pgout entry' 'v514 pgout pre scan' 'v514 pgout post scan' 'v514 pgout pre block'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V514; exit 1; }
echo "V514_BUILD_OK"
cat "$OUT/MD5.txt"
