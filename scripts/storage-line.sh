#!/bin/bash
# storage-line.sh -- G0245D v774..v783 storage-line full pipeline runner.
#
# Reproduces on any machine the exact chain used to produce v783:
#   source patches -> kernel build -> persona/amfi binary patches
#   -> payload FAT -> UNXNFAT1 encode -> boot.img assembly -> verify.
#
# Layout (all overridable by env):
#   G0245D_BASE     parent of everything          (default /home/myth)
#   G0245D_RUNTIME  UniXNU runtime/out tree       (default $BASE/g0245d-clean/UniXNU-runtime)
#   G0245D_UNIXNU   unixnu CLI dir                (default $BASE/UniXNU-runtime)
#   G0245D_DEV      DEV tree (driver, pack_fd)    (default $BASE/dev-v668)
#   G0245D_FIX      fixtures dir (fat.img, adt)   (default $BASE/v768rd)
#   G0245D_AUTO     baseline/pack outputs         (default $BASE/g0245d-auto/auto)
#   G0245D_IPSW     restore IPSW                  (default $BASE/g0245d-clean/assets/iPhone10,3,iPhone10,6_16.5_20F66_Restore.ipsw)
#   G0245D_VER      target version                (default v783)
#   G0245D_REPO     this repo checkout (for patch scripts)
#   FORCE_PATCHES=1 re-apply source patches even if stamp exists
#   SKIP_PATCHES=1  skip source patch application
#
# Prerequisites: unixnu tool (runtime generated from IPSW), mtools (mcopy/mdir/mformat),
# python3, llvm-nm/strings, this repo's scripts/linux/patch_*.py.
set -euo pipefail

BASE="${G0245D_BASE:-/home/myth}"
RT="${G0245D_RUNTIME:-$BASE/g0245d-clean/UniXNU-runtime}"
UNI="${G0245D_UNIXNU:-$BASE/UniXNU-runtime}"
DEV="${G0245D_DEV:-$BASE/dev-v668}"
FIX="${G0245D_FIX:-$BASE/v768rd}"
AUT="${G0245D_AUTO:-$BASE/g0245d-auto/auto}"
IPSW="${G0245D_IPSW:-$BASE/g0245d-clean/assets/iPhone10,3,iPhone10,6_16.5_20F66_Restore.ipsw}"
VER="${G0245D_VER:-v783}"
REPO="${G0245D_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
export G0245D_RUNTIME_ENV="$RT"

say()  { printf '\n===== %s =====\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# ---------- 0. layout validation (explicit messages, never raw FileNotFoundError) ----------
say "0. layout validation"
[ -d "$RT/out/g0245d/ios-16.5-20F66/g0245d/tree" ] || die "runtime tree missing at $RT -- generate it with: $UNI/unixnu setup --ipsw <ipsw> (see docs/STORAGE-LINE.md)"
[ -x "$UNI/unixnu" ]                               || die "unixnu CLI not found at $UNI/unixnu"
[ -d "$DEV/drivers/NativeUfs8996" ]                || die "DEV tree missing at $DEV (clone the DEV repo; it provides drivers/ and tools/pack_fd.py)"
[ -f "$DEV/tools/pack_fd.py" ]                     || die "pack_fd.py missing at $DEV/tools/pack_fd.py"
[ -f "$FIX/fat.img" ]                              || die "fat.img fixture missing at $FIX (60MB FAT template; recreate per docs/STORAGE-LINE.md or fetch from G0245D-xnu-bringup releases)"
[ -f "$FIX/adt-v770.bin" ]                         || die "adt fixture missing at $FIX/adt-v770.bin (also bundled in this repo under fixtures/)"
[ -f "$AUT/v769-highmem/fd-bootshim-v769.bin" ]    || die "bootshim missing at $AUT/v769-highmem/ (also bundled in this repo under fixtures/fd-bootshim-v769.bin)"
[ -f "$AUT/v764-realroot/boot.img" ]               || die "boot.img baseline missing at $AUT/v764-realroot/ (41MB; fetch from G0245D-xnu-bringup releases)"
[ -f "$IPSW" ]                                     || die "IPSW missing at $IPSW"
[ -f "$REPO/scripts/linux/patch_v783.py" ]         || die "patch scripts not found under $REPO/scripts/linux/"
for t in python3 mcopy mdir strings md5sum; do command -v "$t" >/dev/null || die "required tool '$t' not on PATH"; done
echo "layout OK (BASE=$BASE VER=$VER)"

OUT="$AUT/out-$VER"
mkdir -p "$OUT"

# ---------- 1. source patches v774..v783 ----------
say "1. source patches (v774..v783)"
STAMP="$OUT/.patches-applied"
if [ "${SKIP_PATCHES:-0}" = "1" ]; then
  echo "SKIP_PATCHES=1 -> skip"
elif [ -f "$STAMP" ] && [ "${FORCE_PATCHES:-0}" != "1" ]; then
  echo "stamp $STAMP exists -> skip (FORCE_PATCHES=1 to redo)"
else
  XW="$RT/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work"
  [ -d "$XW" ] || die "xnu-work source cache missing at $XW"
  export G0245D_BASE="$BASE"
  for p in patch_v774.py patch_v775.py patch_v776.py patch_v777.py \
           patch_v778.py patch_v778b.py patch_v781.py patch_v782.py patch_v783.py; do
    echo "--- $p"
    python3 "$REPO/scripts/linux/$p" || die "$p failed (if already applied, use SKIP_PATCHES=1)"
  done
  date -Iseconds > "$STAMP"
fi

# ---------- 2. kernel build ----------
say "2. kernel build (incremental clean of touched objects)"
OBJ="$RT/out/g0245d/ios-16.5-20F66/g0245d/tree/build/xnu/ios-obj/DEVELOPMENT_ARM64_BCM2837"
T="$RT/out/g0245d/ios-16.5-20F66/g0245d/tree"
find "$OBJ" -name 'arm_init.o'  -print -delete
find "$OBJ" -name 'IOKitBSDInit.o' -print -delete
find "$OBJ" -name 'mach.development.bcm2837*' -print -delete
find "$T/build" -name 'NativeUfs8996.o' -print -delete
find "$T/build" -name 'libNativeUfs8996*' -print -delete
( cd "$UNI" && ./unixnu kernel --skip-setup -j "$(nproc)" --ipsw "$IPSW" ) 2>&1 \
  | grep -E "error|Error|error:|traceback|Traceback|kernel.macho sha256|undefined" | tail -25

K="$RT/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho"
[ -f "$K" ] || die "kernel.macho not produced at $K"
ls -l "$K"; md5sum "$K"

# version markers
if [ "$VER" = "v783" ]; then
  echo -n "782 sg fmt: ";  strings -a "$K" | grep -c "782 sg%u oc%x st%x sk%x"
  echo -n "g0245d_blk_sk: "; llvm-nm --defined-only "$K" 2>/dev/null | grep -c "_g0245d_blk_sk"
  echo -n "ufsblockReqSense: "; llvm-nm --defined-only "$K" 2>/dev/null | grep -c "ufsblockReqSense"
fi

# ---------- 3. persona (cpu->xpu) + AMFI binary patches ----------
say "3. persona + amfi binary patches"
python3 "$REPO/scripts/linux/patch_persona.py" "$K"              "$OUT/kernel.macho.xpu"
python3 "$REPO/scripts/linux/patch_amfi.py"    "$OUT/kernel.macho.xpu" "$OUT/kernel.macho.$VER"
KT="$OUT/kernel.macho.$VER"
md5sum "$KT"

# ---------- 4. payload FAT + UNXNFAT1 encode ----------
say "4. payload FAT + encode"
cp -f "$FIX/fat.img" "$FIX/payload-$VER.img"
mcopy -o -i "$FIX/payload-$VER.img" "$KT"            ::/EFI/UniXNU/Payloads/kernel.macho
mcopy -o -i "$FIX/payload-$VER.img" "$FIX/adt-v770.bin" ::/EFI/UniXNU/Payloads/kernel.macho.adt
mdir -i "$FIX/payload-$VER.img" ::/EFI/UniXNU/Payloads | tail -5

python3 - "$FIX/payload-$VER.img" "$OUT/payload.$VER.packed" "$RT/out/feeds/mu_basecore-8f10084c" <<'PY'
import sys, pathlib, os
sys.path.insert(0, os.environ['G0245D_RUNTIME_ENV'] + '/scripts')
from unixnu import ramdisk
src, dst, root = sys.argv[1], sys.argv[2], sys.argv[3]
ramdisk.encode(src, dst, root)
data = pathlib.Path(dst).read_bytes()
pad = pathlib.Path(dst + '.pad')
pad.write_bytes(data + bytes(-len(data) % 512))
print('packed', len(data), 'padded', pad.stat().st_size)
PY

# ---------- 5. boot.img assembly ----------
say "5. boot.img assembly"
FD="${G0245D_FD:-$AUT/v769-highmem/fd-bootshim-v769.bin}"
BK="${G0245D_BOOT_BASE:-$AUT/v764-realroot/boot.img}"
( cd "$DEV/tools" && python3 pack_fd.py \
    --base "$BK" --fd "$FD" --ramdisk "$OUT/payload.$VER.packed.pad" \
    --out "$OUT/boot.img" ) 2>&1 | tail -8
ls -l "$OUT/boot.img"; md5sum "$OUT/boot.img"

# ---------- 6. verify ----------
say "6. verify (decode round-trip)"
python3 - "$OUT/payload.$VER.packed" <<'PY'
import sys, hashlib, pathlib, os
sys.path.insert(0, os.environ['G0245D_RUNTIME_ENV'] + '/scripts')
from unixnu import ramdisk
ramdisk.decode(sys.argv[1], '/tmp/rt-verify.img')
d = pathlib.Path('/tmp/rt-verify.img').read_bytes()
print('decoded fat bytes:', len(d), 'md5:', hashlib.md5(d).hexdigest())
PY
rm -rf /tmp/rt-v && mkdir -p /tmp/rt-v
mcopy -o -s -i /tmp/rt-verify.img ::/EFI/UniXNU/Payloads/kernel.macho /tmp/rt-v/kernel.macho 2>/dev/null
got=$(md5sum /tmp/rt-v/kernel.macho | cut -d' ' -f1)
want=$(md5sum "$KT" | cut -d' ' -f1)
echo "decoded kernel md5: $got"
echo "expected          : $want"
[ "$got" = "$want" ] || die "round-trip mismatch"
echo "PASS: $OUT/boot.img ready to flash (fastboot flash boot $OUT/boot.img)"
