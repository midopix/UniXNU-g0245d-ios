#!/bin/bash
# 本机 Ubuntu 构建 v519（v501 线）：定位 splx(s) 之后 90 行的卡点。
# v518 照片（10:48:02）：stage 停 v515 pgout splx（探针紧挨 splx(s) 之前），
#   v518 bindcall skipped / v517 pre tgroup / post tgroup / pre protectarg / v516 pre protectarg 全出
#   -> 整段 entry→splx 走通，卡点在 splx(s) 之后、pre iothread 之前的 90 行（含 vm_page_free_reserve）。
# 在 splx 之后密集插 3 探针：post splx / pre reserve / post reserve；终点沿用 v515 pre iothread。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v519
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) insert v519 probes (idempotent) ==="
"$PY" - "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tsplx(s);\n\n\tthread_set_thread_name(current_thread(), "VM_pageout_scan");\n',
     '\tsplx(s);\n\n' + probe('v519 post splx')
     + '\tthread_set_thread_name(current_thread(), "VM_pageout_scan");\n',
     'v519 post splx'),
    ('\tif (vm_page_free_reserved < VM_PAGE_FREE_RESERVED(processor_count)) {\n',
     probe('v519 pre reserve')
     + '\tif (vm_page_free_reserved < VM_PAGE_FREE_RESERVED(processor_count)) {\n',
     'v519 pre reserve'),
    ('\t}\n\n\tbzero(&vm_pageout_queue_external, sizeof(struct vm_pageout_queue));\n',
     '\t}\n\n' + probe('v519 post reserve')
     + '\tbzero(&vm_pageout_queue_external, sizeof(struct vm_pageout_queue));\n',
     'v519 post reserve'),
]
changed = False
for old, new, tag in STEPS:
    if tag in s:
        print('  %s already present' % tag)
        continue
    n = s.count(old)
    if n != 1:
        raise SystemExit('%s anchor count !=1: %d' % (tag, n))
    s = s.replace(old, new, 1)
    print('  %s inserted' % tag)
    changed = True
if changed:
    p.write_text(s)
print('v519 probes:', sum(1 for _, _, t in STEPS if t in s))
PYEOF
for t in 'v519 post splx' 'v519 pre reserve' 'v519 post reserve'; do
  grep -q "$t" "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V519; exit 1; }
done

echo "=== 1) build ==="
G0245D_VER=v519 \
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
for t in 'v519 post splx' 'v519 pre reserve' 'v519 post reserve'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V519; exit 1; }
done
echo "V519_BUILD_OK"
cat "$OUT/MD5.txt"
