"""icons.py peak.png outdir : launcher icons from a rendered picture of the summit in evening light and a drawn sign (half a sun on the horizon)."""
import sys, os, numpy as np, cv2
src, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True); SS = 4

def sign(n, yh=13.0, k=1.0):
    """alpha of the sign on the 108 dp canvas of an adaptive icon: everything stays inside the circle of 66 dp"""
    N = n * SS; u = 108.0 / N / k; y, x = np.mgrid[0:N, 0:N].astype(np.float32); x = (x + .5) * u - 54.0 / k; y = (y + .5) * u - 54.0 / k
    line = lambda y0, w, h: np.maximum(np.hypot(np.maximum(np.abs(x) - (w - h), 0), y - y0) - h, -h)          # bar with round ends: half width w, half height h
    sun = np.maximum(np.hypot(x, y - yh) - 11.0, y - (yh - 2.6)); d = np.minimum.reduce([sun, line(yh, 24.0, 1.15), line(yh + 5.6, 15.0, 1.15), line(yh + 11.2, 7.0, 1.15)])
    a = np.clip(.5 - d / u, 0, 1); return cv2.resize(a, (n, n), interpolation=cv2.INTER_AREA)

def back(n):
    im = cv2.imread(src).astype(np.float32) / 255.0; h, w = im.shape[:2]; c = (.4925 * w, .475 * h); r = .415 * w
    M = np.float32([[n / (2 * r), 0, n / 2 - c[0] * n / (2 * r)], [0, n / (2 * r), n / 2 - c[1] * n / (2 * r)]]); im = cv2.GaussianBlur(im, (0, 0), max(r / n * .8, .01)); im = cv2.warpAffine(im, M, (n, n), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT)
    y = np.linspace(0, 1, n, dtype=np.float32)[:, None, None]; g = np.array([.30, .145, .075], np.float32)       # bgr: the slope fades into night blue below, so that the sign stands out
    k = np.clip((y - .52) / .24, 0, 1); k = k * k * (3 - 2 * k) * .80; im = np.clip((im - .5) * 1.10 + .53, 0, 1); hsv = cv2.cvtColor(im, cv2.COLOR_BGR2HSV); hsv[..., 1] = np.clip(hsv[..., 1] * 1.28, 0, 1); im = cv2.cvtColor(hsv, cv2.COLOR_HSV2BGR)
    return np.clip(im * (1 - k) + g * k, 0, 1)

def save(name, bgr, a=None):
    im = np.round(np.clip(bgr, 0, 1) * 255).astype(np.uint8)
    if a is not None: im = np.dstack([im, np.round(a * 255).astype(np.uint8)])
    cv2.imwrite(os.path.join(out, name), im, [cv2.IMWRITE_PNG_COMPRESSION, 9])

b, a = back(432), sign(432); white = np.ones_like(b) * np.array([.965, .985, 1.0], np.float32)
save("adaptive_background.png", b); save("adaptive_foreground.png", white, a); save("adaptive_monochrome.png", np.ones_like(b), sign(432, 0.0, 1.22))
full = b * (1 - a[..., None]) + white * a[..., None]; mid = full[72:360, 72:360]                                  # what a launcher shows: the middle 72 of 108 dp
def rounded(n, r):
    N = n * SS; im = cv2.resize(mid, (n, n), interpolation=cv2.INTER_AREA if n < 288 else cv2.INTER_CUBIC); y, x = np.abs(np.mgrid[0:N, 0:N].astype(np.float32) + .5 - N / 2); q = N / 2 - r * N
    d = np.hypot(np.maximum(x - q, 0), np.maximum(y - q, 0)) - r * N; return im, cv2.resize(np.clip(.5 - d, 0, 1).astype(np.float32), (n, n), interpolation=cv2.INTER_AREA)
for name, n, r in (("launcher_192.png", 192, .20), ("icon.png", 128, .20)): save(name, *rounded(n, r))
