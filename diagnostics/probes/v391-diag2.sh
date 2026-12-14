#!/bin/bash
# v391 diag2: search wider for ufshci reference headers
set -u
echo "== search other trees for ufshci =="
for base in $HOME/g0245d-clean $HOME/g0245d-exact $HOME/g0245d-base $HOME/UniXNU-runtime; do
  find $base -maxdepth 6 \( -iname '*ufshci*' -o -iname '*ufs*hw*' \) 2>/dev/null | head -5
done
echo
echo "== linker / ddx sources referencing UICCMD =="
grep -rln 'UIC_COMMAND\|UICCMD\|REG_UIC' $HOME/g0245d-clean 2>/dev/null | head -5
