"""signs.py <fonts> <out.webp> [see.jpg]: shop names and small emblems as a distance field, 1024 x 1280.
19 rows of two names (512 x 64 each), below them 16 emblems of 64 x 64. Typefaces: Open Font License (fontsource), emblems: Material Icons (Apache-2.0).
Order: three names for every shop of rooms.py, then five for shops that are closed."""
import sys, numpy as np, cv2
from PIL import Image, ImageDraw, ImageFont
F, OUT = sys.argv[1:3]
N = [("Café Aurora", "lobster"), ("CAFÉ 27", "limelight"), ("Bistrô do Largo", "playfair-display_700"),
     ("Livraria Central", "cormorant-garamond_700"), ("PÁGINAS", "josefin-sans_700"), ("Livros & Mapas", "yeseva-one"),
     ("ADEGA REAL", "oswald_700"), ("Vinhos & Sabores", "playfair-display_700"), ("Casa do Vinho", "rozha-one"),
     ("Flor & Folha", "great-vibes"), ("JARDIM URBANO", "josefin-sans_700"), ("Florista Verde", "abril-fatface"),
     ("Casa Nórdica", "montserrat_700"), ("MÓVEIS LAR", "bebas-neue"), ("Interiores", "yeseva-one"),
     ("ELETRO CENTRO", "montserrat_700"), ("Som & Imagem", "righteous"), ("DIGITAL", "righteous"),
     ("Barbearia 1928", "alfa-slab-one"), ("NAVALHA", "limelight"), ("Salão Belo", "great-vibes"),
     ("Mercearia da Vila", "lobster"), ("FRUTARIA SOL", "bebas-neue"), ("Empório", "abril-fatface"),
     ("Antiguidades", "cormorant-garamond_700"), ("RELÍQUIAS", "limelight"), ("Galeria Antiga", "playfair-display_700"),
     ("HOTEL MERIDIANO", "josefin-sans_700"), ("Hotel Atlântico", "yeseva-one"), ("EDIFÍCIO CENTRAL", "oswald_700"),
     ("Moda Lume", "playfair-display_700"), ("ATELIER SOFIA", "poiret-one"), ("LINHO & LÃ", "josefin-sans_700"),
     ("Farmácia Luz", "montserrat_700"), ("Padaria Trigo", "lobster"), ("ÓTICA CENTRAL", "oswald_700"), ("Cantina Bella", "rozha-one"), ("TABACARIA", "alfa-slab-one")]
I = ["local_cafe", "menu_book", "wine_bar", "local_florist", "chair", "tv", "content_cut", "shopping_basket", "account_balance", "hotel", "checkroom", "local_pharmacy", "bakery_dining", "visibility", "restaurant", "directions_bike"]
K = 6; im = np.zeros((1280 * K, 1024 * K), np.uint8)
def field(m): a = cv2.distanceTransform((m > 127).astype(np.uint8), cv2.DIST_L2, 5) - cv2.distanceTransform((m <= 127).astype(np.uint8), cv2.DIST_L2, 5); return a
def one(s, f, w, h, most, tall):
    p = f"{F}/{f}.ttf"; import os; p = p if os.path.exists(p) else f"{F}/{f}_400.ttf"; z = 400; t = ImageFont.truetype(p, z); c = Image.new("L", (z * (len(s) + 2), z * 2)); d = ImageDraw.Draw(c); x = z // 2
    if s.isupper() and len(s) > 3 and " " not in f:
        for ch in s: d.text((x, z // 3), ch, font=t, fill=255); x += d.textlength(ch, font=t) + z * .06
    else: d.text((x, z // 3), s, font=t, fill=255)
    b = c.getbbox(); c = c.crop(b); base = h * .5; k = min(w * most / c.width, h * tall / c.height); c = c.resize((max(1, round(c.width * k)), max(1, round(c.height * k))), Image.LANCZOS); o = Image.new("L", (w, h)); o.paste(c, ((w - c.width) // 2, (h - c.height) // 2)); return np.array(o)
for i, (s, f) in enumerate(N): x, y = i % 2, i // 2; im[y * 64 * K:(y + 1) * 64 * K, x * 512 * K:(x + 1) * 512 * K] = one(s, f, 512 * K, 64 * K, .93, .74 if not s.isupper() else .62)
from fontTools.ttLib import TTFont
G = TTFont(f"{F}/material-icons_400.ttf"); L = {}
for t in G["GSUB"].table.LookupList.Lookup:
    for q in t.SubTable:
        q = getattr(q, "ExtSubTable", q)
        for a, v in getattr(q, "ligatures", {}).items():
            for l in v: L[tuple([a] + l.Component)] = l.LigGlyph
cm = G.getBestCmap(); inv = {v: k for k, v in cm.items()}; ft = ImageFont.truetype(f"{F}/material-icons_400.ttf", 54 * K)
for i, n in enumerate(I):
    g = L.get(tuple(cm[ord(c)] for c in n)); u = inv.get(g)
    if u is None: print("no emblem", n); continue
    o = Image.new("L", (64 * K, 64 * K)); ImageDraw.Draw(o).text((32 * K, 32 * K), chr(u), font=ft, fill=255, anchor="mm"); im[19 * 64 * K:, i * 64 * K:(i + 1) * 64 * K] = np.array(o)
d = cv2.resize(field(im) / K, (1024, 1280), interpolation=cv2.INTER_AREA); s = np.clip(.5 + d / 10.0, 0, 1); cv2.imwrite(OUT, (s * 255 + .5).astype(np.uint8), [cv2.IMWRITE_WEBP_QUALITY, 88])
if len(sys.argv) > 3: q = cv2.imread(OUT, 0) / 255.; q = cv2.resize(q, None, fx=1.5, fy=1.5, interpolation=cv2.INTER_LINEAR); cv2.imwrite(sys.argv[3], (np.clip((q - .5) * 8 + .5, 0, 1) * 255).astype(np.uint8))
