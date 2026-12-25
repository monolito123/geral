"""Turns the linear half-float dumps of --shots into PNG (sRGB) files."""
import sys, numpy as np
from PIL import Image
for f in sys.argv[1:]:
    b = open(f, "rb").read(); w, h = np.frombuffer(b[:8], np.uint32); a = np.frombuffer(b[8:], np.float16).reshape(h, w, 4)[..., :3].astype(np.float32)
    a = np.nan_to_num(np.clip(a, 0, 1)); s = np.where(a <= .0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - .055); Image.fromarray((s * 255 + .5).astype(np.uint8)).save(f[:-4])
