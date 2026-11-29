"""Bake portrait HUD textures with Pillow. Run with python3 tools/paint_hud_skins.py."""
from math import cos, pi, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1] / "client/assets/ui"
SKINS = {
    "teutons": ((34, 45, 55), (89, 105, 112), (133, 39, 36), (197, 147, 77)),
    "vikings": ((48, 32, 23), (112, 71, 44), (29, 87, 144), (193, 130, 70)),
    "ottomans": ((20, 34, 42), (78, 102, 100), (17, 112, 103), (222, 178, 100)),
    "japanese": ((46, 27, 22), (132, 53, 32), (23, 92, 61), (211, 153, 86)),
}


def shade(rgb, change):
    return tuple(max(0, min(255, c + int(change))) for c in rgb)


def metal(draw, box, color, radius=8):
    for i, light in enumerate((-42, 26, 60, 8, -26, -13, 5)):
        x, y, u, v = box
        draw.rounded_rectangle((x + i, y + i, u - i, v - i), radius=max(2, radius - i),
                               fill=shade(color, light))


def grain(size, rgb, material, seed, light=16):
    rng = Random(seed)
    tile = Image.new("RGB", size)
    w, h = size
    values = []
    for y in range(h):
        for x in range(w):
            if material in ("vikings", "japanese"):
                phase = y * 0.34 + 1.3 * sin(x * 0.038) + 0.35 * sin(x * 0.11 + y * 0.07)
                pattern = 4 * sin(phase) + 1.5 * sin(3.3 * phase)
            else:
                pattern = 2 * sin(x * 0.12 + y * 0.15) + 2 * cos(x * 0.34 - y * 0.13)
            glint = light * cos(y / h * pi * 0.95)
            values.append(shade(rgb, pattern + glint + rng.randint(-5, 5)))
    tile.putdata(values)
    return tile


def inset(image, box, rgb, material, seed, radius=5, light=14):
    x, y, u, v = box
    size = (u - x + 1, v - y + 1)
    mask = Image.new("L", size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
    image.paste(grain(size, rgb, material, seed, light), (x, y), mask)


def rivet(draw, x, y, r, color):
    draw.ellipse((x - r - 2, y - r - 1, x + r + 2, y + r + 3), fill=shade(color, -85))
    draw.ellipse((x - r, y - r, x + r, y + r), fill=shade(color, -25))
    draw.ellipse((x - r, y - r, x + r - 2, y + r - 2), fill=color)
    draw.ellipse((x - r + 2, y - r + 1, x + 1, y), fill=shade(color, 73))


def frame(civ, colors):
    base, trim, accent, gold = colors
    image = Image.new("RGBA", (224, 192))
    draw = ImageDraw.Draw(image)
    metal(draw, (2, 2, 221, 189), trim, 31)
    inset(image, (6, 6, 217, 185), trim, civ, 101, 27)
    draw.rounded_rectangle((22, 22, 201, 169), 16, fill=shade(trim, -69))
    draw.rounded_rectangle((26, 26, 197, 165), 14, outline=shade(trim, 37), width=2)
    inset(image, (28, 28, 195, 163), base, civ, 103, 12, 7)
    if civ == "teutons":
        for x in (43, 97, 150):
            for y in (5, 175):
                draw.polygon([(x, y), (x + 31, y), (x + 29, y + 10), (x + 2, y + 12)],
                             fill=shade(trim, 7), outline=shade(trim, 38), width=2)
        for y in range(40, 168, 25):
            for x in (5, 199):
                draw.line((x, y, x + 19, y + 4), fill=shade(base, -14), width=3)
    elif civ == "vikings":
        for x in (14, 209):
            for y in range(27, 162, 17):
                for bend in (-1, 1):
                    draw.arc((x - 8, y - 10 * bend - 9, x + 8, y - 10 * bend + 9),
                             225 if bend == 1 else 45, 405 if bend == 1 else 225, fill=shade(trim, 48), width=2)
    elif civ == "ottomans":
        for x in (14, 209):
            draw.line((x, 18, x, 174), fill=shade(gold, -35), width=2)
            for y in range(27, 170, 12):
                draw.polygon([(x, y - 7), (x + 6, y), (x, y + 7), (x - 6, y)], outline=gold, width=1)
        for y in (14, 177):
            for x in range(31, 195, 12):
                draw.ellipse((x - 6, y - 4, x + 6, y + 4), outline=gold)
    else:
        for x in (12, 210):
            draw.line((x, 14, x, 176), fill=shade(accent, -42), width=5)
            draw.line((x - 3, 16, x - 3, 174), fill=shade(trim, 53), width=2)
        for y in (9, 175):
            draw.rounded_rectangle((5, y, 219, y + 9), 5, fill=shade(base, -10), outline=shade(trim, 40), width=2)

    for x, y in ((15, 14), (208, 14), (15, 177), (208, 177)):
        if civ == "ottomans":
            rivet(draw, x, y, 11, gold)
            rivet(draw, x, y, 7, shade(accent, 38))
        else:
            rivet(draw, x, y, 5, gold)
    return image


def plaque(civ, colors, state):
    base, trim, accent, gold = colors
    image = Image.new("RGBA", (112, 88))
    draw = ImageDraw.Draw(image)
    tile = state == "tile"
    fill = (229, 208, 165) if tile else (accent if state == "active" else base)
    pale_tab = state == "tab_inactive" and civ in ("ottomans", "japanese")
    if pale_tab:
        fill = (187, 164, 122) if civ == "ottomans" else (214, 190, 143)
    border = gold if state == "active" else trim
    metal(draw, (1, 1, 110, 85), border, 13)
    inset(image, (8, 8, 103, 78), fill, "paper" if tile or pale_tab else civ, 205, 7, 25 if tile else 17)
    draw.rounded_rectangle((9, 8, 102, 78), 6, outline=shade(border, 35), width=2)
    if tile:
        draw.line((11, 69, 100, 69), fill=shade(fill, -27), width=1)
    for x in (6, 105):
        for y in (7, 79):
            rivet(draw, x, y, 2, border)
    return image


def crest(civ, colors):
    base, trim, accent, gold = colors
    image = Image.new("RGBA", (512, 104))
    draw = ImageDraw.Draw(image)
    if civ == "teutons":
        draw.polygon([(19, 29), (19, 17), (52, 17), (52, 27), (460, 27),
                      (460, 17), (493, 17), (493, 29), (500, 82), (12, 82)], fill=trim, outline=shade(trim, 50), width=3)
    elif civ == "vikings":
        for flip in (False, True):
            profile = [(6, 80), (14, 39), (10, 19), (35, 31), (45, 8), (51, 28), (40, 45), (29, 48), (30, 83)]
            draw.polygon([(512 - x if flip else x, y) for x, y in profile], fill=trim, outline=shade(trim, 48), width=3)
        metal(draw, (17, 37, 495, 84), trim, 18)
    elif civ == "ottomans":
        arch = [(14, 83), (14, 48), (156, 48), (181, 27), (228, 24), (256, 4),
                (284, 24), (331, 27), (356, 48), (497, 48), (497, 83)]
        draw.polygon(arch, fill=base, outline=gold, width=3)
    else:
        roof = [(2, 8), (92, 29), (176, 36), (334, 36), (420, 29), (509, 8),
                (489, 55), (437, 67), (77, 67), (23, 55)]
        draw.polygon(roof, fill=(39, 51, 69), outline=(15, 22, 30), width=4)
        draw.line(roof[:6], fill=(93, 112, 130), width=4)
        draw.line((34, 61, 478, 61), fill=trim, width=8)
    metal(draw, (43, 35, 469, 94), gold, 19)
    inset(image, (51, 43, 461, 86), accent, civ, 456, 11)
    for x in (61, 451):
        rivet(draw, x, 64, 4, gold)
    return image


def emblem(civ, colors):
    base, trim, accent, gold = colors
    image = Image.new("RGBA", (100, 100))
    d = ImageDraw.Draw(image)
    shield = [(50, 5), (86, 15), (87, 56), (75, 77), (50, 95), (25, 77), (13, 56), (14, 15)]
    d.polygon(shield, fill=base, outline=gold, width=4)
    inner = [(50, 13), (78, 22), (79, 53), (67, 72), (50, 85), (33, 72), (21, 53), (22, 22)]
    d.polygon(inner, fill=accent, outline=shade(gold, 55), width=2)
    ink = (254, 229, 172)
    if civ == "teutons":
        d.polygon([(39, 24), (61, 24), (56, 43), (74, 38), (74, 60), (56, 55), (61, 74),
                   (39, 74), (44, 55), (26, 60), (26, 38), (44, 43)], fill=ink)
    elif civ == "vikings":
        d.ellipse((27, 25, 73, 71), fill=shade(accent, -15), outline=ink, width=3)
        d.line((50, 26, 50, 70), fill=gold, width=2)
        rivet(d, 50, 48, 10, gold)
    elif civ == "ottomans":
        d.ellipse((29, 26, 68, 68), fill=ink)
        d.ellipse((41, 23, 69, 57), fill=accent)
        d.polygon([(65, 33), (68, 42), (77, 42), (70, 48), (73, 57), (65, 52),
                   (58, 57), (60, 48), (53, 42), (62, 42)], fill=ink)
    else:
        for i in range(5):
            angle = i * 2 * pi / 5 - pi / 2
            x, y = 50 + 14 * cos(angle), 48 + 14 * sin(angle)
            d.ellipse((x - 11, y - 11, x + 11, y + 11), fill=(160, 60, 36), outline=ink, width=2)
        rivet(d, 50, 48, 5, gold)
    return image


def medallion(civ, colors, active):
    base, trim, accent, gold = colors
    image = Image.new("RGBA", (144, 144))
    d = ImageDraw.Draw(image)
    if active:
        d.ellipse((1, 1, 142, 142), fill=(*shade(accent, 80), 220))
        image = image.filter(ImageFilter.GaussianBlur(5))
        d = ImageDraw.Draw(image)
    for n, color in enumerate((shade(base, -30), shade(trim, -25), trim, shade(gold, -54),
                               shade(gold, 36), gold, shade(base, -20), shade(trim, 28))):
        m = 8 + n * 2
        d.ellipse((m, m, 143 - m, 143 - m), fill=color)
    inset(image, (25, 25, 118, 118), accent if active else base, civ, 125, 47, 28)
    for angle in range(0, 360, 60):
        a = angle * pi / 180
        rivet(d, 72 + round(57 * cos(a)), 72 + round(57 * sin(a)), 2, gold)
    return image


def glyph(name):
    image = Image.new("RGBA", (120, 120))
    d = ImageDraw.Draw(image)
    light, edge, dark = (255, 230, 174), (193, 148, 88), (42, 26, 20)

    def polygon(points, fill=light):
        shadow = [(x + 2, y + 4) for x, y in points]
        d.polygon(shadow, fill=(0, 0, 0, 150))
        d.polygon(points, fill=fill, outline=dark, width=3)

    if name == "select":
        for flip_x, flip_y in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
            polygon([(60 + x * flip_x, 60 + y * flip_y) for x, y in
                     [(40, 20), (49, 20), (49, 49), (20, 49), (20, 40), (40, 40)]])
    elif name == "build":
        polygon([(20, 96), (69, 46), (83, 57), (32, 109)], edge)
        polygon([(36, 31), (62, 9), (109, 52), (86, 76)], (198, 210, 215))
        d.line((45, 31, 63, 16, 101, 51), fill=(242, 246, 240), width=5)
    elif name == "keep":
        polygon([(16, 102), (16, 35), (22, 35), (22, 26), (32, 26), (32, 35), (41, 35),
                 (41, 21), (51, 21), (51, 30), (55, 30), (55, 14), (65, 14), (65, 30),
                 (73, 30), (73, 21), (80, 21), (80, 35), (90, 35), (90, 26), (99, 26),
                 (99, 35), (105, 35), (105, 102)], edge)
        d.rectangle((21, 56, 99, 64), fill=light)
        d.rounded_rectangle((50, 73, 71, 108), 10, fill=dark)
        for x in (28, 84):
            d.rectangle((x, 47, x + 7, 53), fill=dark)
    elif name == "idle":
        d.ellipse((18, 63, 103, 111), fill=edge, outline=dark, width=3)
        d.ellipse((33, 26, 86, 83), fill=light, outline=dark, width=3)
        polygon([(25, 50), (31, 39), (35, 24), (49, 17), (53, 11), (66, 11),
                 (71, 18), (83, 27), (90, 44), (95, 50), (93, 58), (25, 58)], (241, 186, 73))
        d.line((43, 59, 43, 77), fill=edge, width=3)
    elif name == "army":
        for flip in (1, -1):
            polygon([(60 + (x - 60) * flip, y) for x, y in
                     [(13, 13), (35, 19), (88, 75), (96, 67), (103, 74), (92, 87),
                      (107, 103), (98, 111), (82, 95), (71, 104), (63, 97), (73, 87), (20, 36)]],
                    (218, 225, 221))
        d.line((22, 23, 80, 82), fill=(255, 252, 223), width=3)
    elif name in ("gold", "pop"):
        if name == "gold":
            d.ellipse((16, 15, 106, 106), fill=(117, 77, 24), outline=dark, width=3)
            d.ellipse((17, 11, 100, 99), fill=(224, 170, 47), outline=light, width=5)
            d.ellipse((29, 23, 88, 86), fill=(181, 121, 26), outline=light, width=3)
            d.line((57, 34, 50, 43, 50, 67, 66, 67), fill=light, width=7)
        else:
            d.ellipse((31, 8, 86, 64), fill=(190, 221, 230), outline=dark, width=3)
            d.rounded_rectangle((19, 60, 101, 109), 19, fill=(156, 191, 206), outline=dark, width=3)
    elif name == "metal":
        polygon([(13, 76), (30, 42), (80, 18), (106, 36), (111, 64), (57, 103)], (137, 163, 181))
        polygon([(13, 76), (30, 42), (80, 18), (106, 36), (56, 69)], (218, 234, 234))
        d.line((56, 69, 57, 96), fill=(77, 103, 128), width=4)
    elif name == "wood":
        for x, y in [(35, 34), (54, 59), (35, 77)]:
            polygon([(x - 18, y - 12), (x + 37, y - 29), (x + 49, y - 11), (x + 10, y + 19)], (169, 100, 49))
            d.ellipse((x - 18, y - 14, x + 16, y + 20), fill=(223, 164, 100), outline=dark, width=3)
            d.ellipse((x - 10, y - 6, x + 7, y + 12), outline=edge, width=3)
    else:
        polygon([(19, 83), (14, 62), (26, 40), (61, 24), (87, 28), (101, 49), (92, 83),
                 (67, 105), (38, 106)], (204, 81, 54))
        polygon([(69, 32), (74, 16), (106, 10), (102, 24), (91, 45)], (132, 169, 63))
        d.arc((26, 41, 86, 91), 172, 263, fill=(249, 144, 93), width=7)
    return image


def save(image, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, optimize=True)


def main():
    for civ, colors in SKINS.items():
        folder = ROOT / "skins" / civ
        save(frame(civ, colors), folder / "frame.png")
        save(crest(civ, colors), folder / "header.png")
        save(emblem(civ, colors), folder / "crest.png")
        for name in ("tab", "tab_inactive", "active", "tile"):
            save(plaque(civ, colors, name), folder / (name + ".png"))
        for name in ("rail", "rail_active"):
            save(medallion(civ, colors, name == "rail_active"), folder / (name + ".png"))
    for name in ("select", "build", "keep", "idle", "army", "food", "wood", "metal", "gold", "pop"):
        save(glyph(name).resize((72, 72), Image.Resampling.LANCZOS), ROOT / "icons" / (name + ".png"))


if __name__ == "__main__":
    main()
