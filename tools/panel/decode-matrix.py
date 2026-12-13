#!/usr/bin/env python3
"""Pick the rectangle by payload, not by area.

v760 made the frame 1072x1024, i.e. nearly square, and the phone's own bezel
is also nearly square and much larger, so "largest blob with a plausible
aspect" now locks onto the bezel.  The symptom is unmistakable once printed:
two cell columns bright in every row -- the frame's side strips smeared
across the whole sample.

So: warp every plausible rectangle and let the payload header decide.  A wrong
rectangle cannot produce 24 good header bits by accident.
"""
import sys, glob, struct
from collections import Counter
import numpy as np
import cv2

GC, GR = 12, 21
GX, GY = 20, 800
CW, CH = 88, 48
FW, FH = GC * CW + 16, GR * CH + 16
OFF = 8
BASE = 0xFFFFFFF007004000
HDRS = [[int(c) for c in bin(int(v, 16))[2:].zfill(24)]
        for v in ("a55a23", "a55a22", "a55a21")]


def crc16(bs):
    c = 0xFFFF
    for b in bs:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xFFFF if (c & 0x8000) else (c << 1) & 0xFFFF
    return c


def rects(gray):
    _, th = cv2.threshold(gray, 120, 255, cv2.THRESH_BINARY)
    th = cv2.morphologyEx(th, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
    cnts, _ = cv2.findContours(th, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
    out = []
    for c in cnts:
        if cv2.contourArea(c) < 30000:
            continue
        (cx, cy), (w, h), ang = cv2.minAreaRect(c)
        if min(w, h) < 30:
            continue
        if w < h:
            w, h, ang = h, w, ang + 90.0
        if not (0.85 < w / h < 1.30):
            continue
        out.append((cx, cy, w, h, ang))
    return out


def warp(gray, cx, cy, w, h, ang, pad=1.0):
    w2, h2 = w * pad / 2.0, h * pad / 2.0
    box = np.array([[cx - w2, cy - h2], [cx + w2, cy - h2],
                    [cx + w2, cy + h2], [cx - w2, cy + h2]], dtype=np.float32)
    dst = np.array([[0, 0], [FW - 1, 0], [FW - 1, FH - 1], [0, FH - 1]], dtype=np.float32)
    return cv2.warpPerspective(gray, cv2.getPerspectiveTransform(box, dst), (FW, FH))


def sample(W, s, ox, oy):
    m = np.empty((GR, GC), dtype=np.float32)
    hh = max(2, int(CH * s * 0.24))
    hw = max(2, int(CW * s * 0.24))
    for r in range(GR):
        cy = oy + (OFF + r * CH + CH / 2.0) * s
        for c in range(GC):
            cx = ox + (OFF + c * CW + CW / 2.0) * s
            m[r, c] = W[int(cy) - hh:int(cy) + hh, int(cx) - hw:int(cx) + hw].mean()
    return m


def bits(m):
    lo, hi = float(m.min()), float(m.max())
    if hi - lo < 20:
        return None
    t = (lo + hi) / 2.0
    return [1 if v > t else 0 for v in m.ravel()]


def tobytes(bl):
    bl = list(bl) + [0] * (-len(bl) % 8)
    out = bytearray()
    for i in range(0, len(bl), 8):
        v = 0
        for j in range(8):
            v = (v << 1) | bl[i + j]
        out.append(v)
    return bytes(out)


def show(bs):
    esr = struct.unpack("<I", bs[12:16])[0]
    far = struct.unpack("<I", bs[16:20])[0]
    pc = struct.unpack("<I", bs[20:24])[0]
    lr = struct.unpack("<I", bs[25:29])[0]
    c = bs[29] | (bs[30] << 8)
    print("   %s" % bs.hex())
    print("   ver=%d phase=%d step=%d done=%d ec=0x%02x n=%d esr=0x%08x far=0x%08x" %
          (bs[2], bs[3], bs[4], bs[5], bs[10], bs[11], esr, far))
    print("   pc=0x%08x -> 0x%016x | lr=0x%08x | stage=%d | crc=%d/%d %s" %
          (pc, (BASE + pc - 0x07004000) & 0xFFFFFFFFFFFFFFFF, lr, bs[24],
           c, crc16(bs[:29]), "OK" if c == crc16(bs[:29]) else "FAIL"))


d = sys.argv[1]
paths = sorted(glob.glob(d + "/*.jpg"))
locks = []
for p in paths:
    gray = cv2.imread(p, cv2.IMREAD_GRAYSCALE)
    if gray is None:
        continue
    best = (0, None)
    for cx, cy, w, h, ang in rects(gray):
        for pad in (1.0, 1.06):
            W = warp(gray, cx, cy, w, h, ang, pad)
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    bl = bits(sample(W, 1.0, OFF + dx, OFF + dy))
                    if bl is None:
                        continue
                    sc = max(sum(1 for u, v in zip(bl[:24], hd) if u == v) for hd in HDRS)
                    if sc > best[0]:
                        best = (sc, tobytes(bl))
    if best[0] >= 23:
        locks.append(best[1])

print("locked %d/%d" % (len(locks), len(paths)))
for bs, n in Counter(locks).most_common(5):
    print("  %d frames" % n)
    show(bs)
