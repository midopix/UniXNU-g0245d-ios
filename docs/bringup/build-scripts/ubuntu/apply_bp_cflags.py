#!/usr/bin/env python3
"""Idempotent: add -DXNU_BOOT_PROGRESS=$BOOT_PROGRESS to the <obj>.o_CFLAGS_ADD
channels in the G0245D-customized build script (line numbers differ from overlay)."""
import sys, re
p = sys.argv[1]
s = open(p).read()
orig = s
changes = []

# 1) relax interlock: only require XNU_SOURCE_CORECRYPTO14
old = '''  if [ "${XNU_NATIVE_UFS:-0}" != 1 ] || [ "${XNU_OWNER_ROOT_AUDIT:-0}" != 1 ] || \\
     [ "${XNU_SOURCE_CORECRYPTO14:-0}" != 1 ]; then
    echo 'Boot progress requires the audited UFS/owner-root and source-corecrypto build' >&2'''
new = '''  # G0245D deviation: kit hooks weak-imported, resolved by BootProgressStubs.c
  if [ "${XNU_SOURCE_CORECRYPTO14:-0}" != 1 ]; then
    echo 'Boot progress requires the source-corecrypto build' >&2'''
if old in s:
    s = s.replace(old, new, 1); changes.append('interlock')
elif 'Boot progress requires the source-corecrypto build' in s:
    changes.append('interlock(already)')
else:
    changes.append('interlock(MISS!)')

# 2) startup.o CFLAGS_ADD
pat = r'(EXTRA_MAKE_ARGS\+\=\("startup\.o_CFLAGS_ADD=-DXNU_NATIVE_TRUST_CACHE=\$TRUST_CACHE_MODE)("\))'
if re.search(pat, s) and 'startup.o_CFLAGS_ADD=-DXNU_NATIVE_TRUST_CACHE=$TRUST_CACHE_MODE -DXNU_BOOT_PROGRESS' not in s:
    s = re.sub(pat, r'\1 -DXNU_BOOT_PROGRESS=$BOOT_PROGRESS\2', s, count=1); changes.append('startup')
elif 'startup.o_CFLAGS_ADD=-DXNU_NATIVE_TRUST_CACHE=$TRUST_CACHE_MODE -DXNU_BOOT_PROGRESS' in s:
    changes.append('startup(already)')
else:
    changes.append('startup(MISS!)')

# 3) bsd_init.o - insert boot progress at start of the CFLAGS_ADD value
pat = r'(EXTRA_MAKE_ARGS\+\=\("bsd_init\.o_CFLAGS_ADD=)(-DXNU_SHENG_PMGR)'
if re.search(pat, s) and 'bsd_init.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS' not in s:
    s = re.sub(pat, r'\1-DXNU_BOOT_PROGRESS=$BOOT_PROGRESS \2', s, count=1); changes.append('bsd_init')
elif 'bsd_init.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS' in s:
    changes.append('bsd_init(already)')
else:
    changes.append('bsd_init(MISS!)')

# 4) kern_exec.o
pat = r'(EXTRA_MAKE_ARGS\+\=\("kern_exec\.o_CFLAGS_ADD=)(-DXNU_NATIVE_AIR_INIT)'
if re.search(pat, s) and 'kern_exec.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS' not in s:
    s = re.sub(pat, r'\1-DXNU_BOOT_PROGRESS=$BOOT_PROGRESS \2', s, count=1); changes.append('kern_exec')
elif 'kern_exec.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS' in s:
    changes.append('kern_exec(already)')
else:
    changes.append('kern_exec(MISS!)')

# 5) arm_init/kern_exit/video_console standalone CFLAGS_ADD before EXTRA_CFLAGS line
anchor = 'EXTRA_CFLAGS="$EXTRA_CFLAGS -DXNU_BOOT_PROGRESS=$BOOT_PROGRESS"'
block = '''if [ "$BOOT_PROGRESS" = 1 ]; then
  EXTRA_MAKE_ARGS+=("arm_init.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS=1")
  EXTRA_MAKE_ARGS+=("kern_exit.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS=1")
  EXTRA_MAKE_ARGS+=("video_console.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS=1")
fi
'''
if anchor in s and 'arm_init.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS=1' not in s:
    s = s.replace(anchor, block + anchor, 1); changes.append('standalone')
elif 'arm_init.o_CFLAGS_ADD=-DXNU_BOOT_PROGRESS=1' in s:
    changes.append('standalone(already)')
else:
    changes.append('standalone(MISS!)')

if s != orig:
    open(p, 'w').write(s)
print('CHANGES:', ', '.join(changes))
