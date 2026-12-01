#!/bin/bash
# 本机 Ubuntu 构建 v513（v501 线）：确认 PID 1 线程（bsdinit_task）是否运行。
#
# v512 照片（09:51:50）：走到 "v512 post freedelayed" 后停。vm_pageout() 是
# /*NOTREACHED*/ daemon，"v512 enter pageout" 探针插在它之后永远打不出，
# 所以系统很可能已正常进入 pageout daemon。
#
# 但面板没有 "load_init_program enter"——PID 1 线程（bsdinit_task）需要被
# 调度运行才执行 load_init_program。无定时器中断 => 没有抢占调度 => PID1
# 线程起不来。本版确认这条链：
#   kern_sig.c: ast_bsd 里 bsd_init_done=1 -> bsdinit_task()
#   bsd_init.c: bsdinit_task() -> ux_handler_setup -> vm_init_before_launchd
#               -> load_init_program
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v513
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsdinit_task probes (idempotent) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" "$XW/bsd/kern/kern_sig.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

# bsd_init.c: bsdinit_task 链
p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('void\nbsdinit_task(void)\n{\n', 'v513 bsdinit enter', 'after'),
    ('\tux_handler_setup();\n', 'v513 bsdinit uxhandler', 'after'),
    ('\tvm_init_before_launchd();\n', 'v513 bsdinit vminit', 'after'),
    ('\tload_init_program(p);\n', 'v513 bsdinit lip call', 'before'),
]
for anchor, tag, where in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('bsd_init anchor missing for %s' % tag)
    if where == 'before':
        s = s.replace(anchor, probe(tag) + anchor, 1)
    else:
        s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)

# kern_sig.c: bsd_init_done 触发点
p = Path(sys.argv[2]); s = p.read_text()
anchor = '\tif (!bsd_init_done) {\n\t\tbsd_init_done = 1;\n\t\tbsdinit_task();\n\t}\n'
tag = 'v513 ast bsdinit fire'
if tag not in s:
    if anchor not in s:
        raise SystemExit('kern_sig anchor missing')
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v513 patched')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v513 bsdinit enter" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/bsd_init.c" || { echo PATCH_NO_V513; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v513 \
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
for t in 'v513 bsdinit enter' 'v513 bsdinit uxhandler' 'v513 bsdinit vminit' 'v513 bsdinit lip call' 'v513 ast bsdinit fire'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V513; exit 1; }
echo "V513_BUILD_OK"
cat "$OUT/MD5.txt"
