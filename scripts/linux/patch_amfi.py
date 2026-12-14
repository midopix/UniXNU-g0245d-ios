#!/usr/bin/env python3
"""Skip AMFI's PMGR latch by turning its "already latched" test into an
unconditional branch.

AMFI (ConfigurationSettings) does:
    ldrb  w8, [done_flag]
    cbnz  w8, skip                 ; already latched -> continue
    serviceMatching("ApplePMGRNub")
    nub = waitForMatchingService(...)   ; NULL on a non-Apple device tree
    nub = safeMetaCast(nub, gApplePMGRNubMetaClass)
    cbz   x0, panic("AMFI: No PMGR?")

Rewriting the cbnz as `b skip` makes AMFI behave as if the latch had already
been applied, so it neither needs ApplePMGRNub nor panics.
"""
import struct, sys

K = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else K

TARGET_VA = 0xfffffff00470174c
EXPECT = 0x35000468          # cbnz w8, +0x8c
REPLACE = 0x14000023         # b    +0x8c

d = bytearray(open(K, "rb").read())

ncmds = struct.unpack_from("<I", d, 16)[0]
off = 32
segs = {}
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", d, off)
    if cmd == 0x19:
        name = d[off+8:off+24].split(b"\0")[0].decode()
        vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", d, off+24)
        segs[name] = (vmaddr, vmsize, fileoff, filesize)
    off += cmdsize


def va2off(va):
    for name, (vmaddr, vmsize, fileoff, filesize) in segs.items():
        if filesize and vmaddr <= va < vmaddr + filesize:
            return fileoff + (va - vmaddr)
    return None


fo = va2off(TARGET_VA)
assert fo is not None, "target VA not mapped"

def word(va):
    o = va2off(va)
    return struct.unpack_from("<I", d, o)[0]

# anchors around the site so a rebuilt kernel cannot silently mis-patch
assert word(0xfffffff004701744) == 0xb000ada8, "anchor 1 (adrp x8, flag) changed"
assert word(0xfffffff004701750) == 0x90ffb960, "anchor 2 (adrp x0, cstring) changed"
assert word(0xfffffff004701754) == 0x91302800, "anchor 3 (add #0xc0a ApplePMGRNub) changed"
cur = struct.unpack_from("<I", d, fo)[0]
print("current word at 0x%016x: 0x%08x" % (TARGET_VA, cur))
assert cur == EXPECT, "expected cbnz w8, +0x8c at the patch site"

struct.pack_into("<I", d, fo, REPLACE)

orig = open(K, "rb").read()
diff = [i for i in range(len(orig)) if orig[i] != d[i]]
print("bytes changed:", len(diff), [hex(i) for i in diff])
assert 1 <= len(diff) <= 4 and all(fo <= i < fo + 4 for i in diff), \
    "expected the change confined to the patched word"

open(OUT, "wb").write(bytes(d))
print("wrote", OUT, len(d))
