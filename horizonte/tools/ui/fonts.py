"""fonts.py material-icons-round.woff2 text.woff2 [bold.woff2] out/ : cuts the icon font (Material Icons, Apache-2.0) down to the icons in use and turns the text fonts (Barlow Semi Condensed, OFL-1.1) into ttf."""
import sys
from fontTools.ttLib import TTFont
from fontTools import subset
ICONS = """directions_walk directions_run directions_car flight directions_boat login logout cameraswitch map pause photo_camera settings close play_arrow home volume_up wb_sunny nights_stay cloud water_drop ac_unit landscape location_city terrain navigation place explore my_location add remove arrow_back arrow_upward keyboard_double_arrow_up local_parking campaign speed height info visibility_off visibility flight_takeoff flight_land unfold_more album highlight refresh person anchor pool schedule hd touch_app check chevron_left chevron_right hiking sailing toys rocket_launch park wb_twilight help_outline fast_forward tune public swap_vert keyboard_arrow_up keyboard_arrow_down air thunderstorm foggy grain restart_alt man woman open_with zoom_in vibration speaker_phone sports_esports light_mode dark_mode""".split()
f = TTFont(sys.argv[1]); out = sys.argv[-1]; cmap = f.getBestCmap(); rev = {}
for c, g in cmap.items(): rev.setdefault(c, g)
lig = {}
for lk in f["GSUB"].table.LookupList.Lookup:
    for st in lk.SubTable:
        st = getattr(st, "ExtSubTable", st)
        if hasattr(st, "ligatures"):
            for first, L in st.ligatures.items():
                for l in L: lig[tuple([first] + l.Component)] = l.LigGlyph
names = {}; missing = []
for n in ICONS:
    g = lig.get(tuple(cmap.get(ord(c)) for c in n))
    if g is None: missing.append(n)
    else: names[n] = g
o = subset.Options(); o.layout_features = []; o.glyph_names = False; o.notdef_outline = False; o.hinting = False; o.name_IDs = [0, 1, 2, 13, 14]; s = subset.Subsetter(o); s.populate(glyphs=list(names.values())); order = {n: i for i, n in enumerate(names)}
for t in f["cmap"].tables:
    if t.isUnicode(): t.cmap.clear() if False else None
from fontTools.ttLib.tables._c_m_a_p import cmap_format_4
t = cmap_format_4(4); t.platformID, t.platEncID, t.language = 3, 1, 0; t.cmap = {0xE000 + i: names[n] for n, i in order.items()}; f["cmap"].tables = [t]
s = subset.Subsetter(o); s.populate(unicodes=list(t.cmap)); s.subset(f); f.flavor = None; f.save(out + "/icons.ttf"); print("missing", missing)
print("const I := {" + ", ".join(f"{n} = {i}" for n, i in order.items()) + "}")
for i, p in enumerate(sys.argv[2:-1]): g = TTFont(p); g.flavor = None; g.save(out + ["/text.ttf", "/bold.ttf", "/light.ttf"][i])
