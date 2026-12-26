#!/usr/bin/env python3
"""Rounds the coordinates in the tables of the city to a few millimetres or centimetres, so that they pack better. Run last; running it again changes nothing."""
import os, zlib, numpy as np
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/city/")
#        file, columns, steps per unit of each column (0: untouched)
for f, n, k in (("gardens.bin", 8, (0, 64, 256, 64, 512, 64, 64, 64)), ("trees.bin", 5, (16, 16, 0, 64, 64)), ("buildings.bin", 11, (32, 32, 32, 32, 32, 64, 0, 0, 0, 0, 0))):
    a = np.fromfile(D + f, np.float32).reshape(-1, n); q = a.copy()
    for i, s in enumerate(k):
        if s: q[:, i] = np.round(a[:, i] * s) / s
    print(f, len(a), "rows, packed", len(zlib.compress(a.tobytes(), 9)), "->", len(zlib.compress(q.tobytes(), 9)), "largest change", np.abs(q - a).max(0).round(4).tolist()); q.tofile(D + f)
