#!/bin/bash
# v555 (kernel line): parse_machfile returned LOAD_BADMACHO(2) for the init program.
#
# v554 panel (14:01 photo):
#   stage: 7s v484 parse out=2 | lf=255 dr=0        <- dr=0: no stage was ever dropped,
#   ... ring: v484 p3 c=1b 32 2a 80000028 c c 26 29 1d then "parse out=2"
# Commands decoded: LC_UUID(0x1b) LC_BUILD_VERSION(0x32) LC_SOURCE_VERSION(0x2a)
# LC_MAIN(0x80000028) LC_LOAD_DYLIB(0xc) LC_FUNCTION_STARTS(0x26) LC_DATA_IN_CODE(0x29)
# LC_CODE_SIGNATURE(0x1d).  The v484 probe prints BEFORE handling each command, so the
# command after 0x1d never even printed -> the iteration died right after that print,
# which is exactly where the per-command prevalidation sits:
#     if (os_add_overflow(offset, lcp->cmdsize, &offset) ||
#         lcp->cmdsize < sizeof(struct load_command) || offset > cmds_size) {
#             ret = LOAD_BADMACHO; break;
#     }
#
# v555 adds exactly two probes (both one-shot per exec, no logic change):
#   v555 pv off=.. cs=.. tot=.. cmd=..   inside that prevalidation failure body
#   v555 ret=.. hs=.. ve=.. lm=.. sz=..  just before parse_machfile returns
#                                        (hs=found_header_segment, ve=validentry,
#                                         lm=using_lcmain, sz=macho_size)
#
# Reading: if `v555 pv` shows up, the header's sizeofcmds and the last command disagree
# (bad cmdsize or a truncated file -> check how the ramdisk reports the size).
# If only `v555 ret=2` shows up, the failure came from a later pass-3 post-check.
set -o pipefail
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$( { cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v554" 2>/dev/null || cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v553"; } && pwd )}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v555}
ML=$XW/bsd/kern/mach_loader.c
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3
[ -d "$XW" ] || { echo "NO_XW $XW"; exit 1; }
[ -f "$ML" ] || { echo "NO_ML $ML"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }

echo "=== 0) two probes in parse_machfile (idempotent) ==="
"$PY" - "$ML" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'v555 pv off=' in s:
    print('already applied')
else:
    a_old = ('\t\t\tif (os_add_overflow(offset, lcp->cmdsize, &offset) ||\n'
             '\t\t\t    lcp->cmdsize < sizeof(struct load_command) ||\n'
             '\t\t\t    offset > cmds_size) {\n'
             '\t\t\t\tret = LOAD_BADMACHO;\n'
             '\t\t\t\tbreak;\n'
             '\t\t\t}\n')
    a_new = ('\t\t\tif (os_add_overflow(offset, lcp->cmdsize, &offset) ||\n'
             '\t\t\t    lcp->cmdsize < sizeof(struct load_command) ||\n'
             '\t\t\t    offset > cmds_size) {\n'
             '\t\t\t\tV484_STAGE("v555 pv off=%llu cs=%u tot=%u cmd=%x",\n'
             '\t\t\t\t    (unsigned long long)offset, (unsigned)lcp->cmdsize,\n'
             '\t\t\t\t    (unsigned)cmds_size, (unsigned)lcp->cmd);\n'
             '\t\t\t\tret = LOAD_BADMACHO;\n'
             '\t\t\t\tbreak;\n'
             '\t\t\t}\n')
    b_old = ('\tif (ret == LOAD_BADMACHO && found_xhdr) {\n'
             '\t\tret = LOAD_BADMACHO_UPX;\n'
             '\t}\n'
             '\n'
             '\tkfree_data(addr, alloc_size);\n')
    b_new = ('\tif (ret == LOAD_BADMACHO && found_xhdr) {\n'
             '\t\tret = LOAD_BADMACHO_UPX;\n'
             '\t}\n'
             '\n'
             '\tV484_STAGE("v555 ret=%d hs=%d ve=%d lm=%d sz=%llu",\n'
             '\t    (int)ret, (int)found_header_segment, (int)result->validentry,\n'
             '\t    (int)result->using_lcmain, (unsigned long long)macho_size);\n'
             '\n'
             '\tkfree_data(addr, alloc_size);\n')
    for old in (a_old, b_old):
        n = s.count(old)
        if n != 1:
            raise SystemExit('anchor !=1 (%r): %d' % (old[:48], n))
    s = s.replace(a_old, a_new, 1).replace(b_old, b_new, 1)
    p.write_text(s); print('applied')
PYEOF
grep -q 'v555 pv off=' "$ML" && grep -q 'v555 ret=%d' "$ML" || { echo PATCH_NO_V555; exit 1; }

echo "=== 1) build ==="
START=$(date +%s)
G0245D_VER=v555 G0245D_OUT="$OUT" G0245D_UX="$UX" G0245D_DEV="$DEV" \
G0245D_SOC=${G0245D_SOC:-/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common} \
  bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=$UX/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v555 pv off=' 'v555 ret=%d' 'v484 parse out=%d' 'load_init_program enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V555; exit 1; }
done
cat > "$OUT/build-host.txt" <<EOF
version=v555
host=$(hostname)
built_at=$(date '+%F %T %z')
build_seconds=$(( $(date +%s) - START ))
based_on=snapshot + v555 probes in mach_loader.c (prevalidation + parse_machfile return)
commit=$(git -C "$DEV" rev-parse --short HEAD 2>/dev/null)
note=kernel line; not armed. To flash: echo v555 > \$HOME/g0245d-auto/auto/ARMED
EOF
echo "V555_BUILD_OK"
cat "$OUT/MD5.txt"
