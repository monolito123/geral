"""plates.py out.webp : letters and digits for number plates, 36 cells of 32 x 64 px side by side (A-Z, 0-9), white on black."""
import sys
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.truetype(sys.argv[2] if len(sys.argv) > 2 else "assets/ui/bold.ttf", 300); O = Image.new("L", (36 * 32, 64)); T = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"; box = f.getbbox("H"); h = box[3] - box[1]
for i, c in enumerate(T):
    b = f.getbbox(c); w = b[2] - b[0]; g = Image.new("L", (400, 400)); ImageDraw.Draw(g).text((200 - w / 2 - b[0], 40 - box[1]), c, font=f, fill=255); W = w; tw = min(int(round(W / h * 58 * .70)), 28); O.paste(g.crop((int(200 - W / 2), 37, int(200 + W / 2), 43 + h)).resize((tw, 60), Image.LANCZOS), (i * 32 + (32 - tw) // 2, 2))
O.save(sys.argv[1], quality=70, method=6)
