"""Иконка LIFE OS: «циферблат дня». Генерирует обычную, тёмную и tinted (iOS 18) версии 1024×1024."""
import math, sys, json
from PIL import Image, ImageDraw

S = 1024
SS = 4  # суперсэмплинг для гладких краёв
out = sys.argv[1]

def arc(d, cx, cy, r, w, a0, a1, color):
    # углы в «минутах суток»: 0 = верх, по часовой
    box = [cx - r, cy - r, cx + r, cy + r]
    d.arc(box, start=a0 / 1440 * 360 - 90, end=a1 / 1440 * 360 - 90, fill=color, width=w)

def draw(variant):
    n = S * SS
    bg = {"light": (10, 14, 23, 255), "dark": (0, 0, 0, 0), "tinted": (0, 0, 0, 0)}[variant]
    img = Image.new("RGBA", (n, n), bg)
    d = ImageDraw.Draw(img)
    if variant == "light":
        # ровный вертикальный градиент без колец
        top, bot = (8, 12, 21), (18, 27, 40)
        for y in range(0, n, SS):
            t = y / n
            c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,)
            d.rectangle([0, y, n, y + SS], fill=c)
    cx = cy = n / 2
    R = n * 0.335
    W = int(n * 0.075)
    track = {"light": (28, 35, 51, 255), "dark": (36, 44, 62, 255), "tinted": (90, 90, 90, 255)}[variant]
    mint = {"light": (121, 229, 174, 255), "dark": (121, 229, 174, 255), "tinted": (235, 235, 235, 255)}[variant]
    peri = {"light": (139, 156, 248, 255), "dark": (139, 156, 248, 255), "tinted": (170, 170, 170, 255)}[variant]
    amber = {"light": (244, 184, 96, 255), "dark": (244, 184, 96, 255), "tinted": (255, 255, 255, 255)}[variant]
    d.ellipse([cx - R - W / 2, cy - R - W / 2, cx + R + W / 2, cy + R + W / 2], outline=track, width=W)
    gap = 14
    for a0, a1, c in [(540, 700, mint), (720, 780, peri), (790, 1000, mint), (1010, 1090, peri)]:
        arc(d, cx, cy, R + W / 2, W, a0 + gap / 2, a1 - gap / 2, c)
    # внутреннее кольцо готовности
    r2 = R * 0.62
    w2 = int(n * 0.05)
    d.ellipse([cx - r2 - w2 / 2, cy - r2 - w2 / 2, cx + r2 + w2 / 2, cy + r2 + w2 / 2], outline=track, width=w2)
    d.arc([cx - r2 - w2 / 2, cy - r2 - w2 / 2, cx + r2 + w2 / 2, cy + r2 + w2 / 2], start=-90, end=-90 + 360 * 0.72, fill=mint, width=w2)
    for t in (0, 0.72):  # скруглённые концы
        ang = math.radians(-90 + 360 * t)
        px, py = cx + r2 * math.cos(ang), cy + r2 * math.sin(ang)
        d.ellipse([px - w2 / 2, py - w2 / 2, px + w2 / 2, py + w2 / 2], fill=mint)
    # стрелка «сейчас»
    ang = math.radians(610 / 1440 * 360 - 90)
    hw = n * 0.022
    r_in, r_out = R - W * 0.9, R + W * 1.15
    p0 = (cx + r_in * math.cos(ang), cy + r_in * math.sin(ang))
    p1 = (cx + r_out * math.cos(ang), cy + r_out * math.sin(ang))
    d.line([p0, p1], fill=amber, width=int(hw))
    for p in (p0, p1):
        d.ellipse([p[0] - hw / 2, p[1] - hw / 2, p[0] + hw / 2, p[1] + hw / 2], fill=amber)
    d.ellipse([p1[0] - hw * 1.3, p1[1] - hw * 1.3, p1[0] + hw * 1.3, p1[1] + hw * 1.3], fill=amber)
    img = img.resize((S, S), Image.LANCZOS)
    if variant == "light":
        img = img.convert("RGB")  # без альфа-канала для App Store-совместимости
    return img

files = {"light": "icon-light.png", "dark": "icon-dark.png", "tinted": "icon-tinted.png"}
for v, f in files.items():
    draw(v).save(f"{out}/{f}")

contents = {
    "images": [
        {"filename": files["light"], "idiom": "universal", "platform": "ios", "size": "1024x1024"},
        {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": files["dark"], "idiom": "universal", "platform": "ios", "size": "1024x1024"},
        {"appearances": [{"appearance": "luminosity", "value": "tinted"}], "filename": files["tinted"], "idiom": "universal", "platform": "ios", "size": "1024x1024"},
    ],
    "info": {"author": "xcode", "version": 1},
}
json.dump(contents, open(f"{out}/Contents.json", "w"), indent=2)
