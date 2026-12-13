# The Watch's grass background (and for the iPhone to reuse): option C that the owner picked on 2026-12-13
# (ios/tools/make_grass_samples.py: grass(80, None, 37, 7) on a 410 x 502 Ultra screen = "Closest": blades about 80 px
# long on that screen, a few small water drops, crisp). Original procedural texture, no photos (CC0).
#
# Rendered K times bigger than the Ultra screen with K times longer blades, so filling any watch screen shows the same
# blade size as the sample, downscaled (sharp) everywhere. Seamless: blades and drops that cross an edge are drawn
# again on the other side, so the picture also tiles.
#
#   python3 ios/tools/make_grass_texture.py ios/Shared/grass-c.jpg [K=2.5]
# Needs numpy and Pillow.
import math, sys
import numpy as np
from PIL import Image, ImageDraw

BASE_W, BASE_H = 410, 502   # Apple Watch Ultra 49 mm screen, px (the sample's size)
S = 2                       # supersample, as in the sample


def blade(d, x, y, ang, length, width, base_c, tip_c, curve, hi_side):
    # Same blade as make_grass_samples.py: tapered strip, lit edge, darker midrib.
    n = 12; pts = [(x, y)]; a = ang
    for i in range(n):
        a += curve / n
        pts.append((pts[-1][0] + math.cos(a) * length / n, pts[-1][1] + math.sin(a) * length / n))
    for i in range(n):
        t = i / n; t2 = (i + 1) / n
        w1 = width * (1 - t) ** 0.6 * 0.5 + 0.4; w2 = width * (1 - t2) ** 0.6 * 0.5 + 0.4
        (x1, y1), (x2, y2) = pts[i], pts[i + 1]
        dx, dy = x2 - x1, y2 - y1; l = math.hypot(dx, dy) or 1; nx, ny = -dy / l, dx / l
        c = tuple(int(base_c[k] + (tip_c[k] - base_c[k]) * t) for k in range(3))
        d.polygon([(x1 + nx * w1, y1 + ny * w1), (x2 + nx * w2, y2 + ny * w2), (x2 - nx * w2, y2 - ny * w2),
                   (x1 - nx * w1, y1 - ny * w1)], fill=c)
        hc = tuple(min(255, int(v * 1.45 + 22)) for v in c)
        sx = hi_side * w1 * 0.55; sx2 = hi_side * w2 * 0.55
        d.line([(x1 + nx * sx, y1 + ny * sx), (x2 + nx * sx2, y2 + ny * sx2)], fill=hc, width=max(1, int(width * 0.13)))
        gc = tuple(int(v * 0.78) for v in c)
        d.line([(x1, y1), (x2, y2)], fill=gc, width=max(1, int(width * 0.07)))


def wraps(x, y, reach, w, h):
    """Offsets at which something at (x, y) reaching `reach` px must be drawn again so the picture tiles."""
    xs = [0] + ([w] if x - reach < 0 else []) + ([-w] if x + reach > w else [])
    ys = [0] + ([h] if y - reach < 0 else []) + ([-h] if y + reach > h else [])
    return [(ox, oy) for ox in xs for oy in ys]


def grass(K, blade_px=80, direction=None, seed=37, droplets=7, dead=0.035):
    r = np.random.default_rng(seed)
    w, h = int(BASE_W * K) * S, int(BASE_H * K) * S
    img = Image.new('RGB', (w, h), (8, 26, 8))
    L = blade_px * K * S; Wd = L * 0.12
    layers = 7
    per = int(w * h / (L * Wd) * 0.9)
    for layer in range(layers):
        d = ImageDraw.Draw(img)
        depth = layer / (layers - 1)
        light = 0.38 + 0.62 * depth
        for _ in range(per):
            x = r.uniform(0, w); y = r.uniform(0, h)
            ang = r.uniform(0, 2 * math.pi) if direction is None else direction + r.normal(0, 0.5)
            ln = L * r.uniform(0.6, 1.2); wd = Wd * r.uniform(0.75, 1.3)
            if r.random() < dead:
                base = np.array([95, 88, 45]); tip = np.array([190, 170, 95])
            else:
                v = r.uniform(0, 1)
                base = np.array([18 + 14 * v, 62 + 30 * v, 14 + 8 * v]); tip = np.array([70 + 45 * v, 150 + 55 * v, 38 + 20 * v])
            k = light * r.uniform(0.88, 1.1)
            bc = tuple(int(c) for c in base * k); tc = tuple(int(min(255, c * k)) for c in tip)
            curve = r.normal(0, 0.6); side = 1 if r.random() < 0.5 else -1
            for ox, oy in wraps(x, y, ln + wd, w, h):
                blade(d, x + ox, y + oy, ang, ln, wd, bc, tc, curve, side)
        if layer < layers - 1:
            img = Image.eval(img, lambda v: int(v * 0.9))
    if droplets:
        ov = Image.new('RGBA', img.size, (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
        for _ in range(droplets):
            x = r.uniform(0, w); y = r.uniform(0, h); rad = r.uniform(0.07, 0.13) * L * 0.5 + 3 * S * K
            for ox, oy in wraps(x, y, rad * 1.2, w, h):
                X, Y = x + ox, y + oy
                od.ellipse((X - rad, Y - rad * 0.85, X + rad, Y + rad * 0.85), fill=(170, 215, 160, 55),
                           outline=(5, 25, 5, 110), width=max(1, int(rad * 0.16)))
                od.ellipse((X - rad * 0.3, Y + rad * 0.25, X + rad * 0.55, Y + rad * 0.6), fill=(220, 255, 210, 60))
                hr = rad * 0.26
                od.ellipse((X - rad * 0.42 - hr, Y - rad * 0.38 - hr, X - rad * 0.42 + hr, Y - rad * 0.38 + hr),
                           fill=(255, 255, 255, 235))
        img = Image.alpha_composite(img.convert('RGBA'), ov).convert('RGB')
    return img.resize((w // S, h // S), Image.LANCZOS)


def luminance_stats(img, radius):
    """Mean, brightest pixel and brightest box-blurred (radius px, wrapping) luminance: the blur stands in for the
    glass bubbles' blur; WatchPalette.grassBrightestBlurred records the last number (the 7:1 test depends on it)."""
    a = np.asarray(img, dtype=np.float64) / 255.0
    a = np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
    L = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    n = 2 * radius + 1
    c = np.cumsum(np.cumsum(np.pad(L, ((radius + 1, radius), (radius + 1, radius)), mode='wrap'), 0), 1)
    blurred = (c[n:, n:] - c[:-n, n:] - c[n:, :-n] + c[:-n, :-n]) / (n * n)
    return L.mean(), L.max(), blurred.max()


if __name__ == '__main__':
    out = sys.argv[1]; K = float(sys.argv[2]) if len(sys.argv) > 2 else 2.5
    g = grass(K)
    g.save(out, quality=84, optimize=True, progressive=False)
    mean, mx, bmax = luminance_stats(Image.open(out).convert('RGB'), int(12 * K))  # 12 px at the Ultra sample's scale
    print(f"{g.width}x{g.height} px, blades ~{80 * K:.0f} px; luminance mean {mean:.4f} max {mx:.4f} "
          f"blurred max {bmax:.4f}; decoded {g.width * g.height * 4 / 1048576:.1f} MB")
