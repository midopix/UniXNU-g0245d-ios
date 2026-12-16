#!/usr/bin/env python3
"""Track the P (phase) band over time: print its value per frame."""
import re
import subprocess
from pathlib import Path

import cv2
import numpy as np

D = Path("/mnt/c/Users/Admin/UniWork/9070a5301682/UniWorkSpace/IM/.tmp/scan_v813/frames")
TMP = "/mnt/c/Users/Admin/UniWork/9070a5301682/UniWorkSpace/IM/.tmp/scan_v813/_p.png"

for f in sorted(D.glob("f*.png")):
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
    hit = []
    for (y0, y1) in bands[:5]:
        crop = img[max(0, y0 - 4):min(h, y1 + 4), :]
        up = cv2.resize(crop, None, fx=4.0, fy=4.0, interpolation=cv2.INTER_LANCZOS4)
        _, bw = cv2.threshold(up, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
        cv2.imwrite(TMP, bw)
        out = subprocess.run(
            ["tesseract", TMP, "stdout", "--psm", "7", "-c",
             "tessedit_char_whitelist=P0123456789"],
            capture_output=True, text=True).stdout
        tok = re.sub(r"[^P0-9]", "", out.upper())
        if re.match(r"^P\d{1,3}$", tok):
            hit.append(tok)
    if hit:
        print("%s  %s" % (f.name, " ".join(hit)))
