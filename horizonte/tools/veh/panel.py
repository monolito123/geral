"""panel.py font.ttf out_dir : registration lettering and the instrument panel of the utility aircraft"""
import sys, math; from PIL import Image, ImageDraw, ImageFont
F, O = sys.argv[1:3]; f = lambda s: ImageFont.truetype(F, s)
im = Image.new("L", (1024, 160), 0); d = ImageDraw.Draw(im); t = "PR-HZT"; ft = f(150); b = d.textbbox((0, 0), t, font=ft); w = b[2] - b[0]; g = Image.new("L", (w + 8, b[3] - b[1] + 8), 0); ImageDraw.Draw(g).text((4 - b[0], 4 - b[1]), t, font=ft, fill=255); im.paste(g.resize((1000, 148), Image.LANCZOS), (12, 6)); im.convert("RGB").save(O + "/decal.webp", lossless=True)
def word(t, w, h):
    b = d.textbbox((0, 0), t, font=ft); g = Image.new("L", (b[2] - b[0] + 8, b[3] - b[1] + 8), 0); ImageDraw.Draw(g).text((4 - b[0], 4 - b[1]), t, font=ft, fill=255); return g.resize((w, h), Image.LANCZOS)
a = Image.new("L", (1024, 160), 0); a.paste(word("HORIZONTE", 1000, 140), (12, 10)); c_ = Image.new("L", (1024, 160), 0); c_.paste(word("SANTOS", 1000, 140), (12, 10)); Image.merge("RGB", (a, c_, Image.new("L", (1024, 160), 0))).save(O + "/name.webp", lossless=True)
W, H = 2048, 740; k = W / .94; im = Image.new("RGB", (W, H), (30, 31, 33)); d = ImageDraw.Draw(im); X = lambda x: (x + .47) * k; Y = lambda y: H - y * k
for x0, x1 in ((-.465, -.045), (-.04, .125), (.13, .465)): d.rounded_rectangle((X(x0), Y(.335), X(x1), Y(.012)), 14, fill=(23, 24, 26), outline=(44, 45, 48), width=3)
def gauge(cx, cy, r, marks, big, lab, arc=None):
    c = (X(cx), Y(cy)); R = r * k; d.ellipse((c[0] - R * 1.13, c[1] - R * 1.13, c[0] + R * 1.13, c[1] + R * 1.13), fill=(12, 12, 13), outline=(58, 58, 60), width=4); d.ellipse((c[0] - R, c[1] - R, c[0] + R, c[1] + R), fill=(5, 5, 6))
    if arc: a0, a1, col = arc; d.arc((c[0] - R * .93, c[1] - R * .93, c[0] + R * .93, c[1] + R * .93), a0, a1, fill=col, width=8)
    for i, a, t in marks:
        s, q = math.sin(a), -math.cos(a); l = .74 if i else .84; d.line((c[0] + s * R * l, c[1] + q * R * l, c[0] + s * R * .93, c[1] + q * R * .93), fill=(225, 225, 220), width=5 if i else 2)
        if t: ff = f(big); bb = d.textbbox((0, 0), t, font=ff); d.text((c[0] + s * R * .56 - (bb[0] + bb[2]) / 2, c[1] + q * R * .56 - (bb[1] + bb[3]) / 2), t, font=ff, fill=(225, 225, 220))
    ff = f(15); bb = d.textbbox((0, 0), lab, font=ff); d.text((c[0] - bb[2] / 2, c[1] + R * .26), lab, font=ff, fill=(170, 170, 165)); d.ellipse((c[0] - 7, c[1] - 7, c[0] + 7, c[1] + 7), fill=(70, 70, 72))
gauge(-.385, .255, .05, [(v % 40 == 0, v / 340 * 5.2, str(v) if v % 80 == 0 and v else "") for v in range(0, 341, 20)], 22, "KM/H", (-90 + 110 / 340 * 298, -90 + 250 / 340 * 298, (40, 150, 60)))
gauge(-.125, .255, .05, [(v % 5 == 0, v / 50 * 2 * math.pi, str(v // 5) if v % 5 == 0 else "") for v in range(50)], 26, "ALT x100 m")
gauge(-.125, .115, .05, [(True, -math.pi / 2 + v / 10 * 2.8, str(abs(v))) for v in range(-10, 11, 5) if v > -10] + [(False, -math.pi / 2 + v / 10 * 2.8, "") for v in range(-10, 11)], 22, "m/s")
gauge(-.255, .105, .05, [(v % 30 == 0, math.radians(v), {0: "N", 90: "E", 180: "S", 270: "W"}.get(v, "")) for v in range(0, 360, 10)], 28, "HDG")
gauge(-.385, .115, .05, [(v % 5 == 0, -2.3 + v / 30 * 4.6, str(v) if v % 10 == 0 else "") for v in range(0, 31)], 22, "RPM x100", (-90 + math.degrees(-2.3 + 18 / 30 * 4.6), -90 + math.degrees(-2.3 + 26 / 30 * 4.6), (40, 150, 60)))
c = (X(-.255), Y(.215)); d.rounded_rectangle((c[0] - .092 * k, c[1] - .072 * k, c[0] + .092 * k, c[1] + .072 * k), 12, fill=(9, 9, 10), outline=(52, 52, 55), width=4)
# radio stack
for i, (a, b_) in enumerate((("118.35", "121.70"), ("113.90", "110.30"), ("4521", "ALT"))):
    y = .30 - i * .052; d.rectangle((X(-.035), Y(y + .019), X(.12), Y(y - .021)), fill=(14, 14, 15), outline=(50, 50, 52), width=3); d.rectangle((X(-.022), Y(y + .012), X(.085), Y(y - .012)), fill=(6, 8, 6)); d.text((X(-.018), Y(y + .010)), a, font=f(34), fill=(240, 150, 40)); d.text((X(.037), Y(y + .010)), b_, font=f(34), fill=(240, 150, 40)); d.ellipse((X(.093), Y(y + .010), X(.113), Y(y - .010)), fill=(38, 38, 40), outline=(80, 80, 82), width=3)
# navigation screen
d.rounded_rectangle((X(.15), Y(.315), X(.35), Y(.165)), 12, fill=(9, 9, 10), outline=(52, 52, 55), width=4); d.rectangle((X(.162), Y(.302), X(.338), Y(.178)), fill=(10, 30, 26)); pts = [(.162, .20), (.19, .215), (.21, .235), (.235, .24), (.25, .262), (.285, .268), (.30, .29), (.338, .295)]; d.polygon([(X(x), Y(y)) for x, y in pts] + [(X(.338), Y(.178)), (X(.162), Y(.178))], fill=(24, 60, 34)); d.line([(X(.18), Y(.185)), (X(.24), Y(.225)), (X(.31), Y(.285))], fill=(220, 60, 200), width=6)
q = [(.25, .245), (.243, .225), (.25, .23), (.257, .225)]; d.polygon([(X(x), Y(y)) for x, y in q], fill=(240, 240, 240)); d.text((X(.166), Y(.300)), "GS 128  TRK 041", font=f(24), fill=(130, 220, 235))
for i in range(6): x = .165 + i * .032; d.rectangle((X(x), Y(.160), X(x + .018), Y(.148)), fill=(42, 42, 45))
for i in range(4):
    c = (X(.392 + (i % 2) * .044), Y(.29 - (i // 2) * .06)); R = .019 * k; d.ellipse((c[0] - R, c[1] - R, c[0] + R, c[1] + R), fill=(6, 6, 7), outline=(60, 60, 62), width=3); d.arc((c[0] - R * .8, c[1] - R * .8, c[0] + R * .8, c[1] + R * .8), 160, 330, fill=(40, 150, 60), width=6); a = .8 + i * .5; d.line((c[0], c[1], c[0] - math.cos(a) * R * .75, c[1] - math.sin(a) * R * .75), fill=(230, 230, 225), width=4)
for i, t in enumerate(("BAT", "ALT", "PUMP", "BCN", "NAV", "STRB", "LAND", "TAXI", "PITOT", "AVION")):
    x = .15 + i * .031; d.rounded_rectangle((X(x), Y(.085), X(x + .012), Y(.045)), 6, fill=(58, 58, 60) if i not in (0, 1) else (120, 22, 20)); d.rectangle((X(x + .001), Y(.083), X(x + .011), Y(.066)), fill=(140, 140, 140) if i not in (0, 1) else (170, 40, 36)); d.text((X(x) - 6, Y(.105)), t, font=f(14), fill=(190, 190, 185))
for i in range(12): c = (X(-.44 + i * .032), Y(.03)); R = .007 * k; d.ellipse((c[0] - R, c[1] - R, c[0] + R, c[1] + R), fill=(16, 16, 17), outline=(70, 70, 72), width=2)
im.save(O + "/board.png")
