#!/bin/bash
# 本机 Ubuntu 构建 v520（v501 线）：绕过 splx 开中断时的 AST_URGENT 抢占处理。
# v519 照片（10:54:38）：stage 仍停 v515 pgout splx，v519 三探针（post splx/pre reserve/post reserve）
#   一个都没出 -> 卡在 splx(s)=ml_set_interrupts_enabled(TRUE) 本身。
# 根因：machine_routines_common.c:1060 开中断前
#   if (get_preemption_level()==0) while (cpu_pending_ast & AST_URGENT) ast_taken_kernel();
#   ast_taken_kernel() -> thread_preempted_in_kernel() 上下文切换，单核无定时器中断切走回不来。
# 方案：把 while 循环体改成清掉 AST_URGENT 标志（ast_consume 整组）后 break，避免死循环与让核。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v520
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) bypass AST_URGENT in ml_set_interrupts_enabled_with_debug (idempotent) ==="
"$PY" - "$XW/osfmk/arm/machine_routines_common.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
old = ('\t\tif (get_preemption_level() == 0) {\n'
       '\t\t\twhile (thread->machine.CpuDatap->cpu_pending_ast & AST_URGENT) {\n'
       '#if __ARM_USER_PROTECT__\n'
       '\t\t\t\tuintptr_t up = arm_user_protect_begin(thread);\n'
       '#endif\n'
       '\t\t\t\tast_taken_kernel();\n'
       '#if __ARM_USER_PROTECT__\n'
       '\t\t\t\tarm_user_protect_end(thread, up, FALSE);\n'
       '#endif\n'
       '\t\t\t}\n'
       '\t\t}\n')
new = (probe('v520 pre ast')
       + '\t\tif (get_preemption_level() == 0) {\n'
       + '\t\t\twhile (thread->machine.CpuDatap->cpu_pending_ast & AST_URGENT) {\n'
       + probe('v520 ast loop')
       + '\t\t\t\t/* v520: skip ast_taken_kernel (no timer -> context switch never returns); clear flag to avoid loop */\n'
       + '\t\t\t\tthread->machine.CpuDatap->cpu_pending_ast &= ~(ast_t)AST_URGENT;\n'
       + '\t\t\t\tbreak;\n'
       + '\t\t\t}\n'
       + '\t\t}\n'
       + probe('v520 ast done'))
if 'v520 ast done' in s:
    print('v520 already applied')
else:
    n = s.count(old)
    if n != 1:
        raise SystemExit('ast anchor count !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v520 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v520 ast done" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/arm/machine_routines_common.c" || { echo PATCH_NO_V520; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v520 \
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
for t in 'v520 pre ast' 'v520 ast loop' 'v520 ast done'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V520; exit 1; }
done
echo "V520_BUILD_OK"
cat "$OUT/MD5.txt"
