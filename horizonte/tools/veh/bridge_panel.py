"""bridge_panel.py out.webp : fixed lettering of the five displays on the ship's bridge (red: white letters, green: blue lines)."""
import sys, os
from PIL import Image, ImageDraw, ImageFont
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../assets/ui"); w, h = 512, 305; im = Image.new("RGB", (w * 2, h * 3)); d = ImageDraw.Draw(im); F = {s: ImageFont.truetype(f"{A}/bold.ttf", s) for s in (15, 18, 22, 26, 30)}
def put(k): return (k % 2) * w, (k // 2) * h
def X(x): return (x / 3.352 + .5) * w
def Y(y): return (.5 - y * .5) * h
def text(k, x, y, s, size=18, col=(255, 0, 0), anchor="ms"): ox, oy = put(k); d.text((ox + X(x), oy + Y(y)), s, font=F[size], fill=col, anchor=anchor)
def line(k, *p, col=(0, 200, 0), wd=2): ox, oy = put(k); d.line([(ox + X(x), oy + Y(y)) for x, y in p], fill=col, width=wd)
G = (0, 220, 0)
for x, y, s in ((1.12, .76, "HDG  °"), (1.12, .17, "SOG  kn"), (1.12, -.39, "DEPTH  m")): text(0, x, y, s, 18)
for i, s in enumerate(("RANGE 1.3 NM", "HEAD UP", "GAIN 72", "SEA 18  RAIN 5")): text(0, 1.12, -.84, s, 15) if i == 0 else None
line(0, (.52, .92), (.52, -.92)); line(0, (.60, .34), (1.62, .34)); line(0, (.60, -.23), (1.62, -.23)); text(0, 1.12, -.96, "HEAD UP   GAIN 72", 15, G)
text(1, -1.26, .70, "SPEED  kn", 18); text(1, -1.26, -.04, "DEPTH  m", 18); text(1, 1.28, .66, "RUDDER", 18); text(1, 1.28, -.26, "POWER  %", 18); line(1, (-1.62, .14), (-.96, .14)); line(1, (.96, -.10), (1.62, -.10)); text(1, -1.26, -.86, "AUTO  OFF", 15, G); text(1, 1.28, -.86, "GYRO 1", 15, G)
ox, oy = put(2); d.rectangle((ox, oy, ox + w, oy + 24), fill=(0, 60, 0)); text(2, -1.60, .87, "ECDIS   WGS 84   NORTH UP", 15, anchor="ls"); text(2, 1.60, .87, "1 : 20 000", 15, anchor="rs")
text(3, -.80, .84, "PORT", 22); text(3, .80, .84, "STARBOARD", 22); text(3, -.80, -.22, "RPM", 18, G); text(3, .80, -.22, "RPM", 18, G)
for i, s in enumerate(("OIL bar", "OIL °C", "COOLANT", "FUEL P", "FUEL S", "VOLT")): text(3, -1.30 + i * .52, -.56, s, 15); text(3, -1.30 + i * .52, -.92, ("4.8", "86", "81", "67 %", "66 %", "27.6")[i], 18, G)
text(4, 1.12, .78, "HORIZONTE", 26); text(4, 1.12, .60, "X  x 100 m", 15, G); text(4, 1.12, .06, "Z  x 100 m", 15, G); line(4, (.52, .92), (.52, -.92)); line(4, (.60, .22), (1.62, .22)); line(4, (.60, -.34), (1.62, -.34))
for i, s in enumerate(("CH 16   VHF", "AIS   ON", "NAV LIGHTS   AUTO")): text(4, 1.12, -.50 - i * .17, s, 15)
im.save(sys.argv[1], quality=90, method=6); print(im.size, os.path.getsize(sys.argv[1]))
