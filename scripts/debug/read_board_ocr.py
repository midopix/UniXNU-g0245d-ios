#!/usr/bin/env python3
"""Tighter read: per-band votes by vertical position, hex-only OCR."""
import re
import subprocess
from collections import Counter
from pathlib import Path

import cv2
import numpy as np

D = Path("/mnt/c/Users/Admin/UniWork/9070a5301682/UniWorkSpace/IM/.tmp/scan_v813/frames")
TMP = "/mnt/c/Users/Admin/UniWork/9070a5301682/UniWorkSpace/IM/.tmp/scan_v813/_c.png"

by_pos = {0: Counter(), 1: Counter(), 2: Counter(), 3: Counter()}

for f in sorted(D.glob("f*.png"))[40:]:
    img = cv2.imread(str(f), cv2.IMREAD_GRAYSCALE)
    h, w = img.shape
    prof = img.mean(axis=1)
    thr = float(np.median(prof)) + 18.0
    bands, inside, start = [], False, 0
    for y, v in enumerate(prof):
        if v >= thr and not inside:
            inside, start = True, y
        elif v < thr and inside:
            inside = False
            if y - start >= 40:
                bands.append((start, y))
    if len(bands) < 4:
        continue
    bands = bands[:4]
    for pos, (y0, y1) in enumerate(bands):
        crop = img[max(0, y0 - 4):min(h, y1 + 4), :]
        up = cv2.resize(crop, None, fx=4.0, fy=4.0, interpolation=cv2.INTER_LANCZOS4)
        _, bw = cv2.threshold(up, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
        cv2.imwrite(TMP, bw)
        best = ""
        for psm in ("7", "8", "6"):
            out = subprocess.run(
                ["tesseract", TMP, "stdout", "--psm", psm, "-c",
                 "tessedit_char_whitelist=0123456789ABCDEF"],
                capture_output=True, text=True).stdout
            tok = re.sub(r"[^0-9A-F]", "", out.upper())
            if len(tok) > len(best):
                best = tok
        if 5 <= len(best) <= 10:
            by_pos[pos][best] += 1

for pos in range(4):
    print("band %d (top->down):" % pos)
    for v, n in by_pos[pos].most_common(4):
        print("   %-12s %d" % (v, n))
