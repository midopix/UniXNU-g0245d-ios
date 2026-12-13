#!/bin/bash
# 一直挂着等设备：不在 fastboot 就反复重试，直到真的刷进去。
#
# 只重试"没有设备"和"锁被占用"这两种情况；设备在、但刷写本身失败时立刻退出，
# 不把真实故障藏在重试里。
#
# 用法：bash scripts/flash-until.sh <boot.img> <md5> [轮数=240]
# 单实例由 flash-boot.sh 的目录锁保证，本脚本不能并发跑两份。
set -u
IMG=${1:?usage: flash-until.sh <boot.img> <md5> [rounds]}
WANT=${2:?md5 required}
ROUNDS=${3:-240}
HERE=$(cd "$(dirname "$0")" && pwd)

for round in $(seq 1 "$ROUNDS"); do
  echo "== round $round"
  out=$(bash "$HERE/flash-boot.sh" "$IMG" --md5 "$WANT" 2>&1)
  echo "$out" | tr -d '\r' | tail -7
  case "$out" in
    *"flash OK"*) echo "WATCH_DONE"; exit 0;;
  esac
  case "$out" in
    *"waiting for any device"*) echo "no device yet, waiting again";;
    *"another flash-boot.sh holds"*) echo "lock busy, retry after 20s";;
    *) echo "real failure, not retrying automatically"; exit 1;;
  esac
  sleep 15
done
echo "WATCH_GAVE_UP"
exit 1
