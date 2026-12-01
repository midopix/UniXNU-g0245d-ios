#!/bin/bash
# 本机 Ubuntu 构建 v521（v501 线）：v520 已绕过 AST 抢占，但 ml_set_interrupts_enabled(TRUE)
# 被高频反复调用（面板 pre ast/ast done 交替、lost=8 丢帧、IRQ=0/0）。
# 本版把 ast done 探针改成带 __builtin_return_address(0) 的 LR，直接显示调用者地址，
# 用 kernel.macho 符号表反查是谁在循环。保留 v520 的 AST 绕过逻辑。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v521
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) replace ast-done probe with LR-tagged probe (idempotent) ==="
"$PY" - "$XW/osfmk/arm/machine_routines_common.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
old = probe('v520 ast done')
new = ('\t{ extern void boot_progress_stage(const char *);\n'
       '\t  extern int snprintf(char *, unsigned long, const char *, ...);\n'
       '\t  static char v521_lr_buf[64];\n'
       '\t  snprintf(v521_lr_buf, sizeof(v521_lr_buf), "v521 en lr=%p", __builtin_return_address(0));\n'
       '\t  boot_progress_stage(v521_lr_buf); }\n')
if 'v521 en lr=' in s:
    print('v521 already applied')
else:
    n = s.count(old)
    if n != 1:
        raise SystemExit('ast-done anchor count !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v521 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v521 en lr=" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/arm/machine_routines_common.c" || { echo PATCH_NO_V521; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v521 \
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
N=$(strings "$K" | grep -cF 'v521 en lr=' || true)
echo "  gate [$N] v521 en lr="
[ "$N" -gt 0 ] || { echo GATE_FAILED_V521; exit 1; }
echo "V521_BUILD_OK"
cat "$OUT/MD5.txt"
