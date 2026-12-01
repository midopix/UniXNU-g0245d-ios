#!/bin/bash
# 本机 Ubuntu 构建 v512（v501 线）：bsd_init 返回后的启动流程摊开。
#
# v511 照片（09:47:32）：跳过 yield 后 bsd_utaskbootstrap 整链走通！
#   v509 cp thread / v511 cp pinsertchild / v509 ub cloneproc / ub find /
#   ub zalloc / v511 ub pre ipctask / ub pre waitclear / v509 ub done 全出。
#   stage 到 "bsd_init: done"，历史到 "bsd_init: calling mountroot_post_hook"。
#   => bsd_init() 已返回到 kernel_bootstrap_thread。
#
# startup.c 中 bsd_init() 之后：
#   kdebug_free_early_buf -> serial_keyboard_init -> vm_page_init_local_q
#   -> thread_bind -> vm_free_delayed_pages -> vm_pageout() [NOTREACHED, daemon]
#
# 本版插 6 探针逐步切开，定位卡点。vm_pageout 若能进入说明启动线程已正确
# 变成 pageout daemon（后面需要 user-space init，仍受无定时器中断限制）。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v512
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch startup.c post-bsd_init probes (idempotent) ==="
"$PY" - "$XW/osfmk/kern/startup.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tkdebug_free_early_buf();\n', 'v512 post kdebug'),
    ('\tserial_keyboard_init();', 'v512 post serialkbd'),
    ('\tvm_page_init_local_q(machine_info.max_cpus);\n', 'v512 post vmpagelocal'),
    ('\tthread_bind(PROCESSOR_NULL);\n', 'v512 post threadbind'),
    ('\tvm_free_delayed_pages();\n', 'v512 post freedelayed'),
    ('\tvm_pageout();\n', 'v512 enter pageout'),
]
for anchor, tag in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('startup anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v512 probes:', sum(1 for _, t in STEPS if t in Path(sys.argv[1]).read_text()))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v512 enter pageout" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/kern/startup.c" || { echo PATCH_NO_V512; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v512 \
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
for t in 'v512 post kdebug' 'v512 post serialkbd' 'v512 post vmpagelocal' 'v512 post threadbind' 'v512 post freedelayed' 'v512 enter pageout'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V512; exit 1; }
echo "V512_BUILD_OK"
cat "$OUT/MD5.txt"
