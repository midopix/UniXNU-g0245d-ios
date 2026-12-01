#!/bin/bash
# 本机 Ubuntu 构建 v517（v501 线）：细分 thread_vm_bind_group_add / thread_group_vm_add 卡点。
# v516 照片（10:26:49）：stage 停 v516 pre vmbind，post splsched/pre threadlock/pre stack 全出，
#   pre protectarg 没出 -> 卡在 thread_vm_bind_group_add() 或 thread_group_vm_add()。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v517
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch thread-group probes (idempotent) ==="
"$PY" - "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tif (vm_pageout_state.vm_restricted_to_single_processor == TRUE &&\n\t    vps_dynamic_priority_enabled == FALSE) {\n\t\tthread_vm_bind_group_add();\n\t}\n\n\n#if CONFIG_THREAD_GROUPS\n\tthread_group_vm_add();\n#endif /* CONFIG_THREAD_GROUPS */\n',
     '\tif (vm_pageout_state.vm_restricted_to_single_processor == TRUE &&\n\t    vps_dynamic_priority_enabled == FALSE) {\n' + probe('v517 pre bindcall') + '\t\tthread_vm_bind_group_add();\n\t}\n' + probe('v517 post bindcall') + '\n\n#if CONFIG_THREAD_GROUPS\n' + probe('v517 pre tgroup') + '\tthread_group_vm_add();\n#endif /* CONFIG_THREAD_GROUPS */\n' + probe('v517 post tgroup'), 'v517 pre tgroup'),
]
for anchor, repl, tag in STEPS:
    if tag in s:
        continue
    if s.count(anchor) != 1:
        raise SystemExit('anchor count !=1 for %s: %d' % (tag, s.count(anchor)))
    s = s.replace(anchor, repl, 1)
p.write_text(s)
print('v517 probes:', sum(1 for _, _, t in STEPS if t in Path(sys.argv[1]).read_text()))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v517 post tgroup" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V517; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v517 \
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
for t in 'v517 pre bindcall' 'v517 post bindcall' 'v517 pre tgroup' 'v517 post tgroup'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V517; exit 1; }
echo "V517_BUILD_OK"
cat "$OUT/MD5.txt"
