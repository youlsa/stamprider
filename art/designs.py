#!/usr/bin/env python3
"""Design drafts for Stamp Rider: four data-field styles, three stamp alerts, three icons.

Each screen is drawn at 2x the Edge 840 resolution (246x322) and laid out on one sheet.
Run: python3 art/designs.py <out.png>
"""
import math
import random
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 2                       # drawing scale
W, H = 246 * S, 322 * S     # Edge 840 full-screen field
HH = 161 * S                # half-screen field
CJK = "/usr/share/fonts/opentype/noto/NotoSansCJK-{}.ttc"


def font(px, weight="Bold"):
    return ImageFont.truetype(CJK.format(weight), int(px * S), index=1)


RED = (211, 47, 47)
INK = (190, 30, 45)
CREAM = (250, 243, 228)
DARK = (33, 33, 33)
GREY = (150, 150, 150)
BLUE = (21, 101, 192)
GREEN = (46, 125, 50)

# sample ride: Hangang route, 1 of 4 stamped, heading to Yeouido 1.5 km ahead-left
ROUTE = "한강"
BOOTHS = ["아라한강갑문", "여의도", "뚝섬", "광나루"]
GOT = [True, False, False, False]
TARGET = "여의도"
DIST = "1.5"
UNIT = "km"
REL = -25  # degrees, target relative to travel direction


def centered(d, xy, text, f, fill, anchor="mm"):
    d.text(xy, text, font=f, fill=fill, anchor=anchor)


def arrow(d, cx, cy, size, deg, fill, outline=None):
    a = math.radians(deg)
    s, c = math.sin(a), math.cos(a)
    pts = [(0, -1), (0.62, 0.8), (0, 0.42), (-0.62, 0.8)]
    poly = [(cx + (x * c - y * s) * size, cy + (x * s + y * c) * size) for x, y in pts]
    d.polygon(poly, fill=fill, outline=outline)


def ink_stamp(size, text, color=INK, rot=-12, seed=1, sub=None):
    """Round rubber stamp with a little texture, as an RGBA image."""
    rnd = random.Random(seed)
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    lw = max(2, size // 22)
    d.ellipse([lw, lw, size - lw, size - lw], outline=color + (255,), width=lw)
    d.ellipse([lw * 3, lw * 3, size - lw * 3, size - lw * 3], outline=color + (255,), width=max(1, lw // 2))
    f = ImageFont.truetype(CJK.format("Black"), max(8, int(size / (len(text) + 1.6) * 0.95)), index=1)
    d.text((size / 2, size / 2 - (size * 0.06 if sub else 0)), text, font=f, fill=color + (255,), anchor="mm")
    if sub:
        f2 = ImageFont.truetype(CJK.format("Bold"), max(6, min(size // 9, int(size * 0.95 / len(sub)))), index=1)
        d.text((size / 2, size * 0.70), sub, font=f2, fill=color + (255,), anchor="mm")
    # worn ink: knock out small specks
    px = im.load()
    for _ in range(size * size // 14):
        x, y = rnd.randrange(size), rnd.randrange(size)
        r, g, b, a = px[x, y]
        if a:
            px[x, y] = (r, g, b, int(a * rnd.choice([0, 0.3, 0.6])))
    return im.rotate(rot, resample=Image.BICUBIC, expand=False)


def paste(base, im, cx, cy):
    base.alpha_composite(im, (int(cx - im.width / 2), int(cy - im.height / 2)))


# ---------------------------------------------------------------- A: compass
def design_a(h):
    im = Image.new("RGBA", (W, h), (255, 255, 255, 255))
    d = ImageDraw.Draw(im)
    full = h == H
    cx = W / 2
    r = (h * 0.21) if full else h * 0.34
    cy = h * 0.27 if full else h * 0.5
    ax = cx if full else W * 0.25
    d.ellipse([ax - r, cy - r, ax + r, cy + r], outline=(225, 225, 225), width=3 * S)
    d.polygon([(ax, cy - r - 2 * S), (ax - 5 * S, cy - r + 8 * S), (ax + 5 * S, cy - r + 8 * S)], fill=GREY)
    arrow(d, ax, cy, r * 0.78, REL, RED)
    if full:
        centered(d, (cx, h * 0.585), DIST + " " + UNIT, font(40, "Black"), DARK)
        centered(d, (cx, h * 0.715), TARGET + " 인증센터", font(17), DARK)
        y = h * 0.86
        n = len(BOOTHS)
        for i, g in enumerate(GOT):
            x = cx + (i - (n - 1) / 2) * 30 * S
            if g:
                d.ellipse([x - 9 * S, y - 9 * S, x + 9 * S, y + 9 * S], fill=RED)
                centered(d, (x, y), "✓", font(11), (255, 255, 255))
            else:
                d.ellipse([x - 9 * S, y - 9 * S, x + 9 * S, y + 9 * S], outline=(200, 200, 200), width=2 * S)
        centered(d, (cx, h * 0.945), f"{ROUTE} 1/4 · 전체 1/85", font(11, "Medium"), GREY)
    else:
        tx = W * 0.53
        d.text((tx, h * 0.18), TARGET, font=font(17), fill=DARK, anchor="lm")
        d.text((tx, h * 0.48), DIST + " " + UNIT, font=font(30, "Black"), fill=DARK, anchor="lm")
        d.text((tx, h * 0.80), f"{ROUTE} 1/4", font=font(12, "Medium"), fill=GREY, anchor="lm")
    return im


# ---------------------------------------------------------------- B: passport
def design_b(h):
    im = Image.new("RGBA", (W, h), CREAM + (255,))
    d = ImageDraw.Draw(im)
    full = h == H
    # header band like a passport page
    bh = h * (0.33 if full else 0.56)
    d.rectangle([0, 0, W, bh], fill=(32, 54, 99))
    arrow(d, W * 0.17, bh * 0.52, bh * 0.30, REL, (255, 213, 79))
    d.text((W * 0.33, bh * 0.30), TARGET, font=font(18), fill=(255, 255, 255), anchor="lm")
    d.text((W * 0.33, bh * 0.68), DIST + " " + UNIT, font=font(30, "Black"), fill=(255, 255, 255), anchor="lm")
    if full:
        centered(d, (W / 2, h * 0.405), f"— {ROUTE} 자전거길  1 / 4 —", font(12, "Medium"), (120, 100, 80))
        # 2x2 stamp grid
        cell = 92 * S
        for i, (name, g) in enumerate(zip(BOOTHS, GOT)):
            col, row = i % 2, i // 2
            x = W / 2 + (col - 0.5) * (cell + 14 * S)
            y = h * 0.60 + row * (cell * 0.92)
            if g:
                paste(im, ink_stamp(int(cell * 0.92), name[:2], seed=i + 3, rot=-14, sub="12.28"), x, y)
            else:
                r = cell * 0.40
                for k in range(0, 360, 12):  # dashed circle
                    a0, a1 = math.radians(k), math.radians(k + 6)
                    d.line([(x + r * math.cos(a0), y + r * math.sin(a0)), (x + r * math.cos(a1), y + r * math.sin(a1))],
                           fill=(200, 185, 160), width=2 * S)
                centered(d, (x, y), name if len(name) <= 3 else name[:3], font(12, "Medium"), (180, 165, 140))
    else:
        y = bh + (h - bh) / 2
        for i, (name, g) in enumerate(zip(BOOTHS, GOT)):
            x = W * (0.14 + i * 0.24)
            if g:
                paste(im, ink_stamp(int(52 * S), name[:2], seed=i + 3, rot=-14), x, y)
            else:
                d.ellipse([x - 20 * S, y - 20 * S, x + 20 * S, y + 20 * S], outline=(200, 185, 160), width=2 * S)
                centered(d, (x, y), name[:2], font(11, "Medium"), (180, 165, 140))
    return im


# ---------------------------------------------------------------- C: road sign
def design_c(h):
    im = Image.new("RGBA", (W, h), (20, 20, 20, 255))
    d = ImageDraw.Draw(im)
    full = h == H
    m = 8 * S
    sign_h = h * (0.62 if full else 1.0) - m
    d.rounded_rectangle([m, m, W - m, m + sign_h - m], 10 * S, fill=BLUE, outline=(255, 255, 255), width=3 * S)
    inner = m + 6 * S
    # bike pictogram
    bx, by = W * 0.22, m + sign_h * (0.28 if full else 0.34)
    rr = 11 * S
    for dx in (-15 * S, 15 * S):
        d.ellipse([bx + dx - rr, by - rr, bx + dx + rr, by + rr], outline=(255, 255, 255), width=3 * S)
    d.line([(bx - 15 * S, by), (bx - 2 * S, by - 14 * S), (bx + 15 * S, by), (bx + 2 * S, by), (bx - 2 * S, by - 14 * S)],
           fill=(255, 255, 255), width=3 * S)
    d.text((W * 0.42, by - 9 * S), TARGET, font=font(21), fill=(255, 255, 255), anchor="lm")
    d.text((W * 0.42, by + 13 * S), "인증센터", font=font(13, "Medium"), fill=(200, 225, 255), anchor="lm")
    ay = m + sign_h * (0.68 if full else 0.73)
    arrow(d, W * 0.24, ay, 26 * S, REL, (255, 255, 255))
    d.text((W * 0.92, ay), DIST + " " + UNIT, font=font(38, "Black"), fill=(255, 255, 255), anchor="rm")
    if full:
        y0 = h * 0.70
        # route strip: line with booth dots
        d.line([(24 * S, y0 + 26 * S), (W - 24 * S, y0 + 26 * S)], fill=(90, 90, 90), width=6 * S)
        n = len(BOOTHS)
        for i, g in enumerate(GOT):
            x = 24 * S + i * (W - 48 * S) / (n - 1)
            col = RED if g else ((255, 213, 79) if BOOTHS[i] == TARGET else (120, 120, 120))
            d.ellipse([x - 9 * S, y0 + 17 * S, x + 9 * S, y0 + 35 * S], fill=col, outline=(20, 20, 20), width=2 * S)
            centered(d, (x, y0 + 52 * S), BOOTHS[i][:3], font(10, "Medium"), (220, 220, 220) if g or BOOTHS[i] == TARGET else GREY)
        centered(d, (W / 2, y0 + 4 * S), f"{ROUTE}  1 / 4", font(13), (255, 255, 255))
        centered(d, (W / 2, h * 0.955), "전체 1 / 85", font(11, "Medium"), GREY)
    return im


# ---------------------------------------------------------------- D: red booth
def booth(d, cx, base, bw, color=RED):
    bh = bw * 1.9
    x0, y0 = cx - bw / 2, base - bh
    d.rounded_rectangle([x0, y0, x0 + bw, base], bw * 0.12, fill=color)
    d.rectangle([x0 + bw * 0.1, y0 + bh * 0.12, x0 + bw * 0.9, y0 + bh * 0.18], fill=(255, 255, 255))
    for row in range(3):
        for col in range(2):
            gx = x0 + bw * (0.14 + col * 0.38)
            gy = y0 + bh * (0.24 + row * 0.2)
            d.rectangle([gx, gy, gx + bw * 0.33, gy + bh * 0.16], fill=(255, 236, 214))
    d.rectangle([x0 + bw * 0.38, base - bh * 0.12, x0 + bw * 0.62, base - bh * 0.03], fill=(120, 20, 20))


def design_d(h):
    im = Image.new("RGBA", (W, h), (255, 248, 240, 255))
    d = ImageDraw.Draw(im)
    full = h == H
    if full:
        # road perspective
        d.polygon([(W * 0.42, h * 0.10), (W * 0.58, h * 0.10), (W * 0.95, h * 0.55), (W * 0.05, h * 0.55)], fill=(230, 222, 210))
        for k in range(5):
            y = h * (0.14 + k * 0.085)
            d.rectangle([W / 2 - (1 + k) * S, y, W / 2 + (1 + k) * S, y + h * 0.035], fill=(255, 255, 255))
        booth(d, W * 0.33, h * 0.42, 34 * S)  # booth grows as you get close
        arrow(d, W * 0.76, h * 0.20, 20 * S, REL, RED)
        centered(d, (W / 2, h * 0.64), DIST + " " + UNIT, font(42, "Black"), DARK)
        centered(d, (W / 2, h * 0.76), TARGET + " 인증센터", font(17), DARK)
        # progress bar
        x0, x1, y = 26 * S, W - 26 * S, h * 0.875
        d.rounded_rectangle([x0, y - 6 * S, x1, y + 6 * S], 6 * S, fill=(235, 225, 212))
        d.rounded_rectangle([x0, y - 6 * S, x0 + (x1 - x0) * 0.25, y + 6 * S], 6 * S, fill=RED)
        centered(d, (W / 2, h * 0.945), f"{ROUTE} 1/4  ·  전체 1/85", font(11, "Medium"), (140, 120, 100))
    else:
        booth(d, W * 0.17, h * 0.88, 30 * S)
        arrow(d, W * 0.42, h * 0.5, 22 * S, REL, RED)
        d.text((W * 0.58, h * 0.22), TARGET, font=font(16), fill=DARK, anchor="lm")
        d.text((W * 0.58, h * 0.52), DIST + " " + UNIT, font=font(28, "Black"), fill=DARK, anchor="lm")
        d.text((W * 0.58, h * 0.82), f"{ROUTE} 1/4", font=font(12, "Medium"), fill=(140, 120, 100), anchor="lm")
    return im


# ---------------------------------------------------------------- alerts
def alert_1():
    im = Image.new("RGBA", (W, H), CREAM + (255,))
    d = ImageDraw.Draw(im)
    paste(im, ink_stamp(int(190 * S), "여의도", seed=7, rot=-10, sub="2026.12.28"), W / 2, H * 0.40)
    centered(d, (W / 2, H * 0.76), "도장 쾅!", font(30, "Black"), INK)
    centered(d, (W / 2, H * 0.87), f"{ROUTE} 2/4", font(16), (120, 100, 80))
    return im


def alert_2():
    im = Image.new("RGBA", (W, H), RED + (255,))
    d = ImageDraw.Draw(im)
    r = 52 * S
    cx, cy = W / 2, H * 0.32
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255))
    d.line([(cx - 24 * S, cy + 2 * S), (cx - 6 * S, cy + 20 * S), (cx + 26 * S, cy - 18 * S)], fill=RED, width=11 * S, joint="curve")
    centered(d, (W / 2, H * 0.60), "STAMPED!", font(30, "Black"), (255, 255, 255))
    centered(d, (W / 2, H * 0.73), "여의도 인증센터", font(18), (255, 255, 255))
    centered(d, (W / 2, H * 0.84), f"{ROUTE} 2/4  ·  전체 2/85", font(13, "Medium"), (255, 210, 210))
    return im


def alert_3():
    im = Image.new("RGBA", (W, H), (32, 54, 99, 255))
    d = ImageDraw.Draw(im)
    centered(d, (W / 2, H * 0.10), f"{ROUTE} 자전거길", font(17), (255, 255, 255))
    page = [16 * S, H * 0.18, W - 16 * S, H * 0.80]
    d.rounded_rectangle(page, 8 * S, fill=CREAM)
    cell = 86 * S
    for i, name in enumerate(BOOTHS):
        col, row = i % 2, i // 2
        x = W / 2 + (col - 0.5) * (cell + 8 * S)
        y = H * 0.34 + row * cell * 0.95
        if i <= 1:
            st = ink_stamp(int(cell * 0.9), name[:2], seed=i + 3, rot=-14 + i * 9, sub="12.28")
            if i == 1:  # the new one, slightly bigger with a glow
                glow = Image.new("RGBA", im.size, (0, 0, 0, 0))
                ImageDraw.Draw(glow).ellipse([x - cell * 0.5, y - cell * 0.5, x + cell * 0.5, y + cell * 0.5], fill=(255, 213, 79, 150))
                im.alpha_composite(glow.filter(ImageFilter.GaussianBlur(8 * S)))
            paste(im, st, x, y)
        else:
            d.ellipse([x - cell * 0.38, y - cell * 0.38, x + cell * 0.38, y + cell * 0.38], outline=(200, 185, 160), width=2 * S)
            centered(d, (x, y), name[:3], font(11, "Medium"), (180, 165, 140))
    centered(d, (W / 2, H * 0.88), "+1 도장!  2 / 4", font(24, "Black"), (255, 213, 79))
    return im


# ---------------------------------------------------------------- icons
def icon(kind, size=140):
    im = Image.new("RGBA", (size * S, size * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = size * S / 2
    if kind == 1:
        booth(d, c, size * S * 0.95, size * S * 0.44)
    elif kind == 2:
        paste(im, ink_stamp(int(size * S * 0.96), "S", seed=2, rot=-12), c, c)
    else:
        d.ellipse([4 * S, 4 * S, size * S - 4 * S, size * S - 4 * S], fill=(32, 54, 99))
        paste(im, ink_stamp(int(size * S * 0.62), "도장", color=(255, 213, 79), seed=4, rot=-14), c, c * 1.05)
    return im


def sheet(out):
    cols = [("A  나침반", design_a), ("B  여권", design_b), ("C  표지판", design_c), ("D  빨간 부스", design_d)]
    gap, top, label = 30 * S, 70 * S, 34 * S
    sw = len(cols) * W + (len(cols) + 1) * gap
    row2 = top + label + H + gap + label + HH + gap * 2
    alerts = [("1  잉크 도장", alert_1()), ("2  빨간 배너", alert_2()), ("3  여권 페이지", alert_3())]
    sh = row2 + label + max(H, 3 * (140 + 16) * S) + gap * 2
    im = Image.new("RGBA", (sw, sh), (238, 238, 238, 255))
    d = ImageDraw.Draw(im)
    d.text((gap, 22 * S), "Stamp Rider 디자인 시안  (Edge 840, 246×322 / 반 화면 246×161)", font=font(20), fill=DARK)
    for i, (name, fn) in enumerate(cols):
        x = gap + i * (W + gap)
        d.text((x, top), name + "  (전체 화면)", font=font(15), fill=DARK)
        im.alpha_composite(fn(H), (x, top + label))
        d.rectangle([x - 1, top + label - 1, x + W, top + label + H], outline=(120, 120, 120))
        y = top + label + H + gap
        d.text((x, y), "반 화면", font=font(13, "Medium"), fill=GREY)
        im.alpha_composite(fn(HH), (x, y + label))
        d.rectangle([x - 1, y + label - 1, x + W, y + label + HH], outline=(120, 120, 120))
    for i, (name, a) in enumerate(alerts):
        x = gap + i * (W + gap)
        d.text((x, row2), "알림 " + name, font=font(15), fill=DARK)
        im.alpha_composite(a, (x, row2 + label))
        d.rectangle([x - 1, row2 + label - 1, x + W, row2 + label + H], outline=(120, 120, 120))
    x = gap + 3 * (W + gap)
    d.text((x, row2), "아이콘 ①②③", font=font(15), fill=DARK)
    for k in range(3):
        ic = icon(k + 1)
        y = row2 + label + k * (ic.height + 16 * S)
        im.alpha_composite(ic, (x + 10 * S, y))
        d.text((x + ic.width + 24 * S, y + ic.height / 2), "①②③"[k], font=font(22), fill=DARK, anchor="lm")
    im.convert("RGB").resize((sw // 2, sh // 2), Image.LANCZOS).save(out)
    print(out, sw // 2, sh // 2)


if __name__ == "__main__":
    sheet(sys.argv[1] if len(sys.argv) > 1 else "designs.png")
