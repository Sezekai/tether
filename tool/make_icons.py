"""Draws Tether's logo and writes every icon the apps need.

The logo: two candy dots (phone and PC) joined by a loopy string, white on a
grape -> pink -> peach rounded square that fills the icon edge to edge.
Run: python tool/make_icons.py   (needs Pillow)
"""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 2048  # drawing size; scaled down for each icon

STOPS = [(0.0, (0x8f, 0x6b, 0xff)), (0.55, (0xff, 0x6f, 0xb1)), (1.0, (0xff, 0xb3, 0x6b))]


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(size):
    """Diagonal gradient, top-left grape to bottom-right peach."""
    small = 256
    g = Image.new("RGB", (small, small))
    px = g.load()
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            for i in range(len(STOPS) - 1):
                t0, c0 = STOPS[i]
                t1, c1 = STOPS[i + 1]
                if t <= t1:
                    px[x, y] = lerp(c0, c1, (t - t0) / (t1 - t0))
                    break
    return g.resize((size, size), Image.BICUBIC)


def string_points(n=900):
    """A loopy string from the bottom-left dot to the top-right dot."""
    # A cubic curve whose handles cross, which draws one round loop in the middle.
    p0, p1, p2, p3 = (0.27, 0.73), (1.02, 0.80), (-0.02, 0.20), (0.73, 0.27)
    pts = []
    for i in range(n + 1):
        t = i / n
        a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t ** 2, t ** 3
        pts.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return pts


def symbol(size, colour=(255, 255, 255, 255), scale=1.0):
    """The white mark on a transparent square."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2

    def P(p):
        return (c + (p[0] - 0.5) * size * scale, c + (p[1] - 0.5) * size * scale)

    w = 0.062 * size * scale
    pts = [P(p) for p in string_points()]
    for (x, y) in pts:
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=colour)
    r = 0.098 * size * scale
    for p in [(0.27, 0.73), (0.73, 0.27)]:
        x, y = P(p)
        d.ellipse([x - r, y - r, x + r, y + r], fill=colour)
    # a small shine on each dot
    shine = (255, 255, 255, 0)
    return img


def rounded_mask(size, radius_frac=0.235):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=int(size * radius_frac), fill=255)
    return m


def logo(size, margin_frac=0.0):
    big = S
    bg = gradient(big).convert("RGBA")
    # soft inner glow at the top-left for a candy look
    glow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([-big * 0.35, -big * 0.35, big * 0.55, big * 0.55], fill=(255, 255, 255, 40))
    glow = glow.filter(ImageFilter.GaussianBlur(big * 0.14))
    bg = Image.alpha_composite(bg, glow)
    # a soft shadow under the mark
    sym = symbol(big)
    shadow = Image.new("RGBA", (big, big), (60, 10, 60, 0))
    shadow.putalpha(sym.split()[3].point(lambda a: int(a * 0.28)))
    shadow = shadow.filter(ImageFilter.GaussianBlur(big * 0.012))
    bg.alpha_composite(shadow, (0, int(big * 0.012)))
    bg = Image.alpha_composite(bg, sym)
    out = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    out.paste(bg, (0, 0), rounded_mask(big))
    if margin_frac:
        inner = int(big * (1 - 2 * margin_frac))
        canvas = Image.new("RGBA", (big, big), (0, 0, 0, 0))
        canvas.paste(out.resize((inner, inner), Image.LANCZOS), ((big - inner) // 2, (big - inner) // 2))
        out = canvas
    return out.resize((size, size), Image.LANCZOS)


def save_ico(path, margin=0.02):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    base = logo(256, margin)
    base.save(path, sizes=[(s, s) for s in sizes])
    print("wrote", path)


def main():
    # In-app logo
    os.makedirs(os.path.join(ROOT, "assets"), exist_ok=True)
    logo(512, 0.0).save(os.path.join(ROOT, "assets", "logo.png"))
    symbol(512).save(os.path.join(ROOT, "assets", "mark.png"))

    # Windows: the helper (tray + exe) and the window
    save_ico(os.path.join(ROOT, "agent", "tether.ico"))
    save_ico(os.path.join(ROOT, "windows", "runner", "resources", "app_icon.ico"))

    # Android: classic icons, plus adaptive (gradient background + white mark)
    res = os.path.join(ROOT, "android", "app", "src", "main", "res")
    dens = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for d, px in dens.items():
        folder = os.path.join(res, f"mipmap-{d}")
        os.makedirs(folder, exist_ok=True)
        logo(px, 0.04).save(os.path.join(folder, "ic_launcher.png"))
        fg_px = int(px * 108 / 48)
        # adaptive foreground: the mark inside the 66% safe zone
        symbol(fg_px, scale=0.62).save(os.path.join(folder, "ic_launcher_foreground.png"))
        gradient(fg_px).save(os.path.join(folder, "ic_launcher_background.png"))
    anydpi = os.path.join(res, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '</adaptive-icon>\n')
    print("wrote android icons")


if __name__ == "__main__":
    main()
