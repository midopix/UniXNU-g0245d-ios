#!/usr/bin/env bash
set -u
D=$WORKSPACE/drivers/NativeUfs8996
echo "== mapPhysical helper (84-100) =="
sed -n '84,100p' "$D/NativeUfs8996.cpp"
echo "== Ufs8996Regs.h constants =="
grep -n "kController\|kPhy\|REG_" "$D/Ufs8996Regs.h" | head -25
