#!/bin/bash
# 一条命令出一版面板固件：生成累积补丁 → 全量构建 → 取镜像 → 打印 md5。
#
# 用法：
#   bash scripts/new-panel-version.sh <ver> <prev> <edit.py> [expect.txt]
#
#   ver        新版本号，如 v762
#   prev       上一版，如 v761（会把 artifacts/<prev>-kernel-line/<prev>-extra.patch 叠上）
#   edit.py    本版改动脚本，需自带 patch()/patch_re() 并接受树路径作为 argv[1]
#   expect.txt 可选，源码闸门要检查的片段，一行一个；**不要写以 # 开头的行**
#              （门禁把 # 当注释跳过，检查会静默失效）
#
# 产物：$G0245D_OUT/<ver>/boot.img（默认 ~/g0245d-auto/auto）
# 刷机另走 scripts/flash-boot.sh 或 scripts/flash-until.sh。
set -uo pipefail
VER=${1:?usage: new-panel-version.sh <ver> <prev> <edit.py> [expect.txt]}
PREV=${2:?prev version required}
EDIT=${3:?edit script required}
EXPECT=${4:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ART="$ROOT/artifacts/$VER-kernel-line"

[ -f "$EDIT" ] || { echo "no such edit script: $EDIT" >&2; exit 1; }
mkdir -p "$ART"
cp "$EDIT" "$ART/edit-panel-$VER.py"

if [ -n "$EXPECT" ]; then
  [ -f "$EXPECT" ] || { echo "no such expect file: $EXPECT" >&2; exit 1; }
  cp "$EXPECT" "$ART/expect.txt"
  if grep -q '^#' "$ART/expect.txt"; then
    echo "WARNING: expect.txt has lines starting with '#'; the gate skips them" >&2
  fi
fi

bash "$ROOT/scripts/gen-extra-cumulative.sh" "$VER" "$PREV" "$ART/edit-panel-$VER.py" || exit 1

cd "$ROOT" || exit 1
REBUILD_INCREMENTAL=0 G0245D_VER="$VER" bash scripts/rebuild-kernel-line.sh 2>&1 | tail -20

OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto}   # 你的构建产物目录
IMG="$OUT/$VER/boot.img"
if [ -f "$IMG" ]; then
  echo "== image: $IMG"
  md5sum "$IMG"
  echo "== flash with:"
  echo "   bash scripts/flash-until.sh <windows-path-to-boot.img> $(md5sum "$IMG" | cut -d' ' -f1)"
else
  echo "== no boot.img produced" >&2
  exit 1
fi
