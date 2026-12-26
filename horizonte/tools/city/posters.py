#!/usr/bin/env python3
"""Four posters for the light boxes of the bus shelters, side by side: posters.py ice.png sea.png desert.png out.png
The three photographs are renders of the game itself (540 x 900, tests/play.gd scenario "shoot")."""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageEnhance
import os
F = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../assets/ui/")
W, H = 1080, 1800
def font(n, s): return ImageFont.truetype(F + n + ".ttf", s)
def photo(p, x=0.5, z=1.0):
    i = Image.open(p).convert("RGB"); w, h = i.size; k = max(W / w, H / h) * z; i = i.resize((round(w * k), round(h * k)), Image.LANCZOS); a = round((i.width - W) * x); b = round((i.height - H) * 0.5); return i.crop((a, b, a + W, b + H))
def shade(i, y0, y1, c, a0, a1):
    m = Image.new("L", (1, H)); [m.putpixel((0, y), round(255 * (a0 + (a1 - a0) * min(max((y - y0) / (y1 - y0), 0), 1)))) for y in range(H)]; i.paste(Image.new("RGB", (W, H), c), (0, 0), m.resize((W, H)))
def text(d, xy, s, f, c, track=0, anchor="ls"):
    if track == 0: d.text(xy, s, font=f, fill=c, anchor=anchor); return
    w = sum(d.textlength(ch, font=f) + track for ch in s) - track; x = xy[0] - (w / 2 if anchor[0] == "m" else (w if anchor[0] == "r" else 0))
    for ch in s: d.text((x, xy[1]), ch, font=f, fill=c, anchor="ls"); x += d.textlength(ch, font=f) + track

def ice(p):
    i = photo(p); shade(i, 0, 760, (8, 34, 78), 0.55, 0.0); shade(i, 1380, 1800, (8, 24, 52), 0.0, 0.72); d = ImageDraw.Draw(i)
    text(d, (70, 260), "ACIMA", font("bold", 210), (255, 255, 255), -4); text(d, (70, 430), "DAS NUVENS", font("bold", 163), (255, 255, 255), -3)
    text(d, (76, 520), "Voos panorâmicos sobre as geleiras", font("text", 52), (226, 238, 252))
    d.line((76, 1640, W - 76, 1640), fill=(255, 255, 255), width=3); text(d, (76, 1722), "HORIZONTE AIR", font("bold", 62), (255, 255, 255), 5); text(d, (W - 76, 1722), "todos os dias, 7 h – 17 h", font("light", 46), (255, 255, 255), 0, "rs"); return i
def sea(p):
    i = photo(p, 0.5); shade(i, 0, 620, (4, 40, 62), 0.45, 0.0); d = ImageDraw.Draw(i); d.rectangle((0, 1500, W, H), fill=(243, 240, 232)); d.rectangle((0, 1500, W, 1512), fill=(196, 58, 40))
    text(d, (W / 2, 220), "O fiorde,", font("light", 150), (255, 255, 255), 0, "ms"); text(d, (W / 2, 380), "sem pressa", font("bold", 168), (255, 255, 255), -2, "ms")
    text(d, (72, 1618), "CRUZEIRO DE UM DIA", font("bold", 70), (16, 44, 66), 2); text(d, (72, 1688), "Do cais central à geleira e de volta", font("text", 46), (16, 44, 66)); text(d, (72, 1750), "Saídas às 9 h e às 14 h", font("text", 46), (196, 58, 40)); return i
def desert(p):
    cream = (244, 232, 208); i = Image.new("RGB", (W, H), cream); k = ImageEnhance.Color(photo(p, 0.6)).enhance(1.25); k = k.resize((960, 1600)).crop((0, 60, 960, 1330)); i.paste(k, (60, 60)); d = ImageDraw.Draw(i); d.rectangle((60, 60, 1019, 1329), outline=(96, 38, 22), width=6)
    text(d, (W / 2, 1492), "MESAS VERMELHAS", font("bold", 122), (150, 54, 28), -1, "ms"); d.line((60, 1536, W - 60, 1536), fill=(96, 38, 22), width=5); text(d, (W / 2, 1618), "PARQUE NACIONAL", font("bold", 64), (96, 38, 22), 16, "ms"); text(d, (W / 2, 1706), "A estrada termina. A vista, não.", font("text", 50), (96, 38, 22), 0, "ms"); return i
def jazz():
    i = Image.new("RGB", (W, H), (18, 24, 46)); d = ImageDraw.Draw(i); r = [(232, 84, 48), (246, 178, 60), (240, 226, 196), (52, 128, 138)]
    for n, (x, y, s, c) in enumerate([(760, 620, 430, r[1]), (300, 900, 330, r[0]), (780, 1120, 210, r[3]), (250, 420, 130, r[2])]): d.ellipse((x - s, y - s, x + s, y + s), fill=c)
    for n in range(13): x = 70 + n * 78; h = [420, 640, 860, 540, 980, 720, 1080, 600, 900, 480, 760, 560, 340][n]; d.rectangle((x, 1240 - h, x + 30, 1240), fill=(18, 24, 46) if n % 2 else r[2])
    for n in range(5): d.line((0, 1000 + n * 34, W, 860 + n * 34), fill=(18, 24, 46), width=7)
    d.rectangle((0, 1240, W, H), fill=(18, 24, 46)); text(d, (66, 1430), "NOITES", font("bold", 178), r[2], -3); text(d, (66, 1592), "DE JAZZ", font("bold", 178), r[1], -3)
    text(d, (72, 1680), "Coreto do Parque Central", font("text", 52), r[2]); text(d, (72, 1744), "Sextas, 20 h. Entrada livre.", font("text", 52), r[0]); return i
P = [ice(sys.argv[1]), sea(sys.argv[2]), desert(sys.argv[3]), jazz()]
o = Image.new("RGB", (2048, 1024)); [o.paste(q.resize((512, 1024), Image.LANCZOS), (n * 512, 0)) for n, q in enumerate(P)]; o.save(sys.argv[4])
s = Image.new("RGB", (4 * 540, 900)); [s.paste(q.resize((540, 900), Image.LANCZOS), (n * 540, 0)) for n, q in enumerate(P)]; s.save(sys.argv[4].replace(".png", "_see.jpg"), quality=88)
