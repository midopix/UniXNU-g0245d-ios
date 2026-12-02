#!/bin/bash
# v556 (kernel line): find WHICH image parse_machfile rejected, and with what size.
#
# v555 panel (14:07): `v555 ret=2 hs=1 ve=0 lm=1 sz=525088` with NO `v555 pv`.
#   launchd's own header is perfectly consistent (ncmds=19, sizeofcmds=3024,
#   sum(cmdsize)=3024, LC_MAIN entryoff 0x12a70 inside __TEXT which is R|X), and
#   ve=0 is normal for an LC_MAIN binary, so nothing in launchd's own parse explains 2.
# What is left: launchd has LC_LOAD_DYLINKER (cmd #9, "/usr/lib/dyld"), so after the
# command loop parse_machfile calls load_dylinker() -> get_macho_vnode() ->
# **parse_machfile(dyld)** and that inner call can return 2 from its early header checks
# (mach_loader.c:937/960), which run BEFORE the per-command probe - exactly why no
# command lines for a second image showed up in the ring.
#
# v556 adds three probes (no logic change):
#   v556 pmf sz= ty= n= d=   at parse_machfile entry (one line per parsed image)
#   v556 dl gv= sz= name=    in load_dylinker, right after get_macho_vnode()
#   v556 dl pr=              in load_dylinker, right after the recursive parse_machfile()
#
# Reading: a second `v556 pmf` line with a suspicious size (0 / not 867928) or an
# unexpected filetype/ncmds means the dylinker image the kernel actually got is not the
# /usr/lib/dyld we have on disk (867928 bytes, ncmds=15). Otherwise `v556 dl gv=` gives
# the error from opening it.
set -o pipefail
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$( { cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v555" 2>/dev/null || cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v553"; } && pwd )}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v556}
ML=$XW/bsd/kern/mach_loader.c
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3
[ -d "$XW" ] || { echo "NO_XW $XW"; exit 1; }
[ -f "$ML" ] || { echo "NO_ML $ML"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }

echo "=== 0) three probes (idempotent) ==="
"$PY" - "$ML" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'v556 pmf sz=' in s:
    print('already applied')
else:
    # 1) parse_machfile entry
    a_old = '\tsize_t          macho_size,       /* size of macho file */\n'
    # 函数体开头是声明块，ret 的初值在声明里（load_return_t ret = LOAD_SUCCESS;），
    # 所以锚在那条声明上，紧跟其后插入入口探针（此时 macho_size/header/depth 都是形参）。
    a_anchor = '\tload_return_t           ret = LOAD_SUCCESS;\n'
    if s.count(a_anchor) != 1:
        raise SystemExit('ret decl anchor !=1: %d' % s.count(a_anchor))
    entry_probe = ('\tV484_STAGE("v556 pmf sz=%llu ty=%u n=%u d=%d",\n'
                   '\t    (unsigned long long)macho_size, (unsigned)header->filetype,\n'
                   '\t    (unsigned)header->ncmds, (int)depth);\n')
    s = s.replace(a_anchor, a_anchor + entry_probe, 1)

    # 2/3) load_dylinker: after get_macho_vnode() and after the recursive parse
    b_old = ('\tret = get_macho_vnode(name, cputype, header,\n'
             '\t    &file_offset, &macho_size, macho_data, &vp, imgp);\n'
             '\tif (ret) {\n'
             '\t\tgoto novp_out;\n'
             '\t}\n')
    b_new = ('\tret = get_macho_vnode(name, cputype, header,\n'
             '\t    &file_offset, &macho_size, macho_data, &vp, imgp);\n'
             '\tV484_STAGE("v556 dl gv=%d sz=%llu name=%.40s", (int)ret,\n'
             '\t    (unsigned long long)macho_size, name);\n'
             '\tif (ret) {\n'
             '\t\tgoto novp_out;\n'
             '\t}\n')
    c_old = ('\tret = parse_machfile(vp, map, thread, header, file_offset,\n'
             '\t    macho_size, depth, slide, 0, myresult, result, imgp);\n')
    c_new = c_old + ('\tV484_STAGE("v556 dl pr=%d", (int)ret);\n')
    for old in (b_old, c_old):
        n = s.count(old)
        if n != 1:
            raise SystemExit('anchor !=1 (%r): %d' % (old[:44], n))
    s = s.replace(b_old, b_new, 1).replace(c_old, c_new, 1)
    p.write_text(s); print('applied')
PYEOF
for t in 'v556 pmf sz=' 'v556 dl gv=' 'v556 dl pr='; do
  grep -qF "$t" "$ML" || { echo "PATCH_NO [$t]"; exit 1; }
done

echo "=== 1) build ==="
START=$(date +%s)
G0245D_VER=v556 G0245D_OUT="$OUT" G0245D_UX="$UX" G0245D_DEV="$DEV" \
G0245D_SOC=${G0245D_SOC:-/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common} \
  bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=$UX/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v556 pmf sz=%llu' 'v556 dl gv=%d' 'v556 dl pr=%d' 'v555 ret=%d' 'load_init_program enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V556; exit 1; }
done
cat > "$OUT/build-host.txt" <<EOF
version=v556
host=$(hostname)
built_at=$(date '+%F %T %z')
build_seconds=$(( $(date +%s) - START ))
based_on=snapshot v555 + v556 probes in mach_loader.c (parse entry / dylinker)
commit=$(git -C "$DEV" rev-parse --short HEAD 2>/dev/null)
note=kernel line; not armed. To flash: echo v556 > \$HOME/g0245d-auto/auto/ARMED
EOF
echo "V556_BUILD_OK"
cat "$OUT/MD5.txt"
