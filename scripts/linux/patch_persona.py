#!/usr/bin/env python3
"""Rewrite the prelinked AppleARMCPU personality's IONameMatch cpu -> xpu.

Why: IODTPlatformExpert compares IONameMatch by prefix, so "cpu" claims every
/cpus/cpuN nub before the native ArmCpu (which has no IONameMatch) can. Apple's
AppleARMCPU::_validateConfiguration() then demands max_cpus / cpu-id /
interrupts / function-* which a non-Apple device tree does not carry, and the
kernel panics with "CPU configuration in device tree is invalid".

The substitution is three bytes for three bytes, so no offset moves.
"""
import sys

src = sys.argv[1]
dst = sys.argv[2] if len(sys.argv) > 2 else src

data = bytearray(open(src, "rb").read())

ANCHOR = (b"<key>AppleARMCPU</key><dict><key>IOClass</key><string>AppleARMCPU</string>"
          b"<key>IOProviderClass</key><string>IOPlatformDevice</string>"
          b"<key>IONameMatch</key><string>cpu</string>")


def find_all(hay, needle):
    out, i = [], 0
    while True:
        i = hay.find(needle, i)
        if i < 0:
            return out
        out.append(i)
        i += 1


hits = find_all(bytes(data), ANCHOR)
print("anchor hits:", len(hits))
if len(hits) != 1:
    print("REFUSING: expected exactly one AppleARMCPU personality anchor")
    sys.exit(1)

off = hits[0]
tail = b"<string>cpu</string>"
pos = off + len(ANCHOR) - len(tail)
assert bytes(data[pos:pos + len(tail)]) == tail, "anchor tail mismatch"

data[pos + len(b"<string>"):pos + len(b"<string>") + 3] = b"xpu"

# structural sanity: only the three bytes changed, size identical
orig = open(src, "rb").read()
if len(orig) != len(data):
    print("REFUSING: size changed")
    sys.exit(1)
diff = [i for i in range(len(orig)) if orig[i] != data[i]]
print("bytes changed:", len(diff), "at", [hex(i) for i in diff])
# "cpu" -> "xpu" only flips the first character (c -> x)
assert len(diff) == 1 and data[diff[0]] == ord("x"), "expected a single c->x byte change"
assert bytes(data[pos + len(b"<string>"):pos + len(b"<string>") + 3]) == b"xpu"

open(dst, "wb").write(bytes(data))
print("wrote", dst, len(data))

# report the personalities region so the log shows what we touched
start = off - 120
print("context:", bytes(data[start:off + 200]).decode("latin-1"))
