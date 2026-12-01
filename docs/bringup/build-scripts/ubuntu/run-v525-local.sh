#!/bin/bash
# v525 (v501 line): v524 closed the vm_pageout story.  The history read, in source order:
#   v519 pre reserve -> post reserve -> v515 pre iothread -> pressure -> reaper ->
#   compressor -> pre continue -> v514 pre scan -> post scan -> pre block
# i.e. bsd_init() returned and the bootstrap thread became the pageout daemon, now
# blocked in vm_pageout_continue()'s thread_block.  That is the normal end of the
# kernel boot path.
# What is NOT yet observed: the init thread running bsd_ast() -> bsdinit_task() ->
# load_init_program().  v525 probes exactly that path and rate-limits the now-proven
# pageout loop probes so they cannot flood the 10-line history.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v525
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) probe ast_taken_user/bsd_ast + rate-limit pageout loop (idempotent) ==="
"$PY" - "$XW/osfmk/kern/ast.c" "$XW/bsd/kern/kern_sig.c" "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag, indent='\t'):
    return (indent + '{ extern void boot_progress_stage(const char *);\n'
            + indent + '  boot_progress_stage("%s"); }\n' % tag)

# 1) ast_taken_user entry
pa = Path(sys.argv[1]); s = pa.read_text()
if 'v525 astuser' in s:
    print('ast.c already applied')
else:
    old = 'ast_taken_user(void)\n{\n\tassert(ml_get_interrupts_enabled() == FALSE);\n'
    new = ('ast_taken_user(void)\n{\n'
           + probe('v525 astuser')
           + '\tassert(ml_get_interrupts_enabled() == FALSE);\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('ast_taken_user anchor !=1: %d' % n)
    pa.write_text(s.replace(old, new, 1))
    print('ast.c applied')

# 2) bsd_ast entry
pb = Path(sys.argv[2]); s = pb.read_text()
if 'v525 bsdast' in s:
    print('kern_sig.c already applied')
else:
    old = ('bsd_ast(thread_t thread)\n{\n'
           '\tproc_t p = current_proc();\n')
    new = ('bsd_ast(thread_t thread)\n{\n'
           + probe('v525 bsdast')
           + '\tproc_t p = current_proc();\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('bsd_ast anchor !=1: %d' % n)
    pb.write_text(s.replace(old, new, 1))
    print('kern_sig.c applied')

# 3) rate-limit the three pageout loop probes (repeat every scan)
pc = Path(sys.argv[3]); s = pc.read_text()
if 'v525 pgloop' in s:
    print('vm_pageout.c already applied')
else:
    for tag, name in (('v514 pgout pre scan', 'scan'),
                      ('v514 pgout post scan', 'postscan'),
                      ('v514 pgout pre block', 'preblock')):
        old = ('\t{ extern void boot_progress_stage(const char *);\n'
               '\t  boot_progress_stage("%s"); }\n' % tag)
        new = ('\t{ extern void boot_progress_stage(const char *);\n'
               '\t  static unsigned v525_n_%s;\n'
               '\t  if (v525_n_%s++ < 1) boot_progress_stage("v525 pgloop %s"); }\n'
               % (name, name, name))
        n = s.count(old)
        if n != 1:
            raise SystemExit('%s anchor !=1: %d' % (tag, n))
        s = s.replace(old, new, 1)
    pc.write_text(s)
    print('vm_pageout.c applied')
PYEOF
for f in "$XW/osfmk/kern/ast.c" "$XW/bsd/kern/kern_sig.c" "$XW/osfmk/vm/vm_pageout.c"; do
  "$PY" -c 'import sys; sys.exit(0 if "v525" in open(sys.argv[1]).read() else 1)' "$f" || {
    echo "PATCH_NO_V525 $f"; exit 1; }
done

echo "=== 1) build ==="
G0245D_VER=v525 \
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
for t in 'v525 astuser' 'v525 bsdast' 'v525 pgloop'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V525; exit 1; }
done
echo "V525_BUILD_OK"
cat "$OUT/MD5.txt"
