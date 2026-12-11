"""Noor promo, the cinematic cut: 60 s, 1080x1920, 30 fps.

An iPhone-style device (metal frame, Dynamic Island, status bar, glass
reflection) moving in 3D with real thickness and a soft shadow; a finger
that taps and swipes exactly where the app was touched (touches.json from
screens_test.dart); kinetic titles; drifting warm light and blurred album
art behind; film grain and a vignette; an original soundtrack with a beat,
whooshes on the cuts and clicks on the taps.

  python3 tool/promo/render3.py <repo> <screens dir> <art dir> <out dir>

<screens dir> is build/promo2 (screens_test.dart), <art dir> the fetched
artwork. Writes <out>/frames/f_00000.png ... and <out>/music.wav.
"""
import json
import math
import os
import random
import sys
import wave
from multiprocessing import Pool

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO, SHOTS, ART, OUT = sys.argv[1:5]
FR = os.path.join(OUT, "frames")
os.makedirs(FR, exist_ok=True)

FPS = 30
# LAYOUT picks the frame shape, so a website can serve one per screen:
#   portrait 1080x1920 (9:16, phones), tall 1080x1350 (4:5, tablets in
#   portrait), square 1080x1080 (1:1), landscape 1920x1080 (16:9, desktop).
LAYOUTS = {
    "portrait": dict(size=(1080, 1920), ts=1.0, tx=0.5, tw=970, chip=110, title=178, sub=312,
                     pcx=0.5, pcy=1160, ps=1.0,
                     f_tx=0.5, f_logo=230, f_name=300, f_tag=500, f_bottom=1830,
                     f_pcx=0.5, f_pcy=1240, f_ps=1.0, f_spread=300),
    "tall": dict(size=(1080, 1350), ts=0.88, tx=0.5, tw=980, chip=50, title=100, sub=214,
                 pcx=0.5, pcy=800, ps=0.76,
                 f_tx=0.5, f_logo=120, f_name=170, f_tag=330, f_bottom=1265,
                 f_pcx=0.5, f_pcy=830, f_ps=0.74, f_spread=250),
    "square": dict(size=(1080, 1080), ts=0.78, tx=0.5, tw=990, chip=34, title=74, sub=170,
                   pcx=0.5, pcy=650, ps=0.62,
                   f_tx=0.5, f_logo=88, f_name=128, f_tag=262, f_bottom=1000,
                   f_pcx=0.5, f_pcy=650, f_ps=0.58, f_spread=225),
    "landscape": dict(size=(1920, 1080), ts=1.05, tx=0.31, tw=960, chip=330, title=400, sub=545,
                      pcx=0.70, pcy=550, ps=0.69,
                      f_tx=0.30, f_logo=290, f_name=360, f_tag=575, f_bottom=700,
                      f_pcx=0.70, f_pcy=575, f_ps=0.80, f_spread=290),
}
LAY = LAYOUTS[os.environ.get("LAYOUT", "portrait")]
W, H = LAY["size"]
TS = LAY["ts"]
TX = W * LAY["tx"]          # centre of the words column
TW = LAY["tw"]              # its width
PCX, PCY, PS = W * LAY["pcx"], LAY["pcy"], LAY["ps"]
GRAIN = float(os.environ.get("GRAIN", "5.0"))
BEAT = 0.9375  # 64 bpm, four beats to a bar
IVORY = (253, 249, 243)
COPPER = (142, 74, 39)
ESPRESSO = (31, 25, 20)
GOLD = (216, 176, 106)
CREAM = (238, 222, 194)

MF = "/opt/fl/flutter/bin/cache/artifacts/material_fonts"
SCRIPT = f"{REPO}/assets/fonts/DancingScript-Bold.ttf"
SERIF = f"{REPO}/assets/fonts/CormorantGaramond-Bold.ttf"
SANS = f"{MF}/Roboto-Regular.ttf"
SANS_M = f"{MF}/Roboto-Medium.ttf"
SANS_B = f"{MF}/Roboto-Bold.ttf"

_fonts = {}


def font(path, size):
    k = (path, int(size))
    if k not in _fonts:
        _fonts[k] = ImageFont.truetype(path, int(size))
    return _fonts[k]


def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x


def ease(x):  # out cubic
    x = clamp(x)
    return 1 - (1 - x) ** 3


def ease_io(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def ease_back(x, s=1.4):
    x = clamp(x)
    x -= 1
    return x * x * ((s + 1) * x + s) + 1


def lerp(a, b, t):
    return a + (b - a) * t


def lerpc(a, b, t):
    return tuple(int(round(lerp(a[i], b[i], t))) for i in range(len(a)))


# ── Device geometry ───────────────────────────────────────────────────────
SW, SH = 600, 1301          # screen, px
K = SW / 393                # logical -> screen px
BEZ, RIM = 13, 9            # black bezel, metal rim
DW, DH = SW + 2 * (BEZ + RIM), SH + 2 * (BEZ + RIM)
PAD = 8                     # room for the side buttons
CW, CH = DW + 2 * PAD, DH + 2 * PAD
R_DEV = 104
R_SCR = R_DEV - BEZ - RIM
DEPTH = 16                  # thickness, px


def rmask(w, h, r, ss=2):
    m = Image.new("L", (w * ss, h * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w * ss - 1, h * ss - 1), r * ss, fill=255)
    return m.resize((w, h), Image.LANCZOS)


_cache = {}


def cached(key, make):
    if key not in _cache:
        _cache[key] = make()
    return _cache[key]


def device_shell():
    """The frame without a screen: titanium rim, black glass border,
    side buttons (RGBA, CW x CH)."""
    def make():
        im = Image.new("RGBA", (CW, CH), (0, 0, 0, 0))
        # Side buttons (action, volume up/down on the left; power right).
        d = ImageDraw.Draw(im)
        metal = (150, 146, 140, 255)
        for (y0, y1) in [(250, 330), (390, 520), (550, 680)]:
            d.rounded_rectangle((0, y0, PAD + 6, y1), 3, fill=metal)
        d.rounded_rectangle((CW - PAD - 6, 420, CW - 1, 620), 3, fill=metal)
        # Rim: a vertical titanium gradient.
        g = np.linspace(0, 1, DH)[:, None]
        top = np.array([206, 201, 194], float)
        mid = np.array([128, 123, 117], float)
        bot = np.array([182, 177, 170], float)
        col = np.where(g < 0.5, top + (mid - top) * (g / 0.5), mid + (bot - mid) * ((g - 0.5) / 0.5))
        rim = np.repeat(col[:, None, :], DW, axis=1)
        x = np.linspace(-1, 1, DW)[None, :, None]
        rim = rim * (1 - 0.18 * np.abs(x) ** 3)  # darker towards the sides
        rim_im = Image.fromarray(rim.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
        im.paste(rim_im, (PAD, PAD), rmask(DW, DH, R_DEV))
        # A thin bright line on the rim's inner and outer edge.
        hl = Image.new("L", (DW * 2, DH * 2), 0)
        ImageDraw.Draw(hl).rounded_rectangle((2, 2, DW * 2 - 3, DH * 2 - 3), R_DEV * 2, outline=150, width=3)
        hl = hl.resize((DW, DH), Image.LANCZOS)
        im.paste(Image.new("RGBA", (DW, DH), (255, 255, 255, 255)), (PAD, PAD), hl)
        # Black glass border.
        bw, bh = DW - 2 * RIM, DH - 2 * RIM
        im.paste(Image.new("RGBA", (bw, bh), (8, 8, 9, 255)), (PAD + RIM, PAD + RIM),
                 rmask(bw, bh, R_DEV - RIM))
        return im
    return cached("shell", make)


SCREEN_MASK = None


def screen_mask():
    return cached("smask", lambda: rmask(SW, SH, R_SCR))


def status_overlay(dark):
    """Status bar (9:41, signal, Wi-Fi, battery), Dynamic Island and home
    bar, for a light or dark app screen."""
    def make():
        im = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        c = (245, 240, 232, 255) if dark else (20, 18, 16, 255)
        # Island.
        iw, ih = int(126 * K), int(37 * K)
        d.rounded_rectangle(((SW - iw) // 2, int(11 * K), (SW + iw) // 2, int(11 * K) + ih), ih // 2,
                            fill=(0, 0, 0, 255))
        # Time.
        f = font(SANS_B, 17 * K * 0.98)
        d.text((int(52 * K), int(21 * K) + ih // 2 - 4), "9:41", font=f, fill=c, anchor="mm")
        # Signal bars.
        x0, yb = int(300 * K), int(36 * K)
        for i in range(4):
            h = int((4 + i * 2.6) * K)
            d.rounded_rectangle((x0 + i * int(5 * K), yb - h, x0 + i * int(5 * K) + int(3.2 * K), yb), 2, fill=c)
        # Wi-Fi: three arcs.
        cx, cy = int(334 * K), int(37 * K)
        for i, r in enumerate([3, 7, 11]):
            rr = r * K
            if i == 0:
                d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=c)
            else:
                d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 225, 315, fill=c, width=int(2.4 * K))
        # Battery.
        bx, by = int(350 * K), int(26 * K)
        bw, bh = int(25 * K), int(12 * K)
        d.rounded_rectangle((bx, by, bx + bw, by + bh), int(3.5 * K), outline=c[:3] + (120,), width=2)
        d.rounded_rectangle((bx + 3, by + 3, bx + bw - 3, by + bh - 3), int(2 * K), fill=c)
        d.rounded_rectangle((bx + bw + 2, by + bh // 2 - 4, bx + bw + 5, by + bh // 2 + 4), 1, fill=c[:3] + (120,))
        # Home bar.
        hw = int(134 * K)
        d.rounded_rectangle(((SW - hw) // 2, SH - int(13 * K), (SW + hw) // 2, SH - int(8 * K)), 4, fill=c)
        return im
    return cached(("status", dark), make)


def glare_band():
    """A soft diagonal band of light, wider than the screen."""
    def make():
        w, h = SW * 3, SH * 2
        y, x = np.mgrid[0:h, 0:w].astype(np.float32)
        u = (x * 0.55 + y * 0.83) / 1000.0
        band = np.exp(-((u - 1.4) / 0.11) ** 2) * 0.55 + np.exp(-((u - 1.75) / 0.04) ** 2) * 0.35
        a = (band * 255 * 0.22).clip(0, 255).astype(np.uint8)
        im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
        im.putalpha(Image.fromarray(a, "L"))
        return im
    return cached("glare", make)


_screens = {}


def screen_img(name):
    if name not in _screens:
        im = Image.open(f"{SHOTS}/{name}.png").convert("RGB").resize((SW, SH), Image.LANCZOS)
        _screens[name] = im
    return _screens[name]


def draw_touch(scr, fingers, ripples):
    """iOS-style touch indicators: a soft white disc where the finger is,
    and a ring spreading out when it taps."""
    if not fingers and not ripples:
        return scr
    layer = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for (x, y, p) in ripples:
        r = (30 + 70 * ease(p))
        a = int(170 * (1 - p))
        d.ellipse((x - r, y - r, x + r, y + r), outline=(255, 255, 255, a), width=5)
    for (x, y, alpha, pressed) in fingers:
        r = 40 * (0.86 if pressed else 1.0)
        # soft shadow
        d.ellipse((x - r - 4, y - r + 4, x + r + 4, y + r + 10), fill=(0, 0, 0, int(40 * alpha)))
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, int(150 * alpha)),
                  outline=(120, 120, 120, int(110 * alpha)), width=3)
        r2 = r * 0.45
        d.ellipse((x - r2, y - r2, x + r2, y + r2), fill=(255, 255, 255, int(90 * alpha)))
    layer = layer.filter(ImageFilter.GaussianBlur(1.2))
    out = scr.convert("RGBA")
    out.alpha_composite(layer)
    return out


def build_device(screen, dark_ui, glare_shift):
    """The device with this screen (RGBA CW x CH)."""
    dev = device_shell().copy()
    scr = screen.convert("RGBA")
    scr.alpha_composite(status_overlay(dark_ui))
    g = glare_band()
    gx = int(SW * 0.9 + glare_shift * SW * 1.2)
    gy = int(SH * 0.4)
    crop = g.crop((gx, gy, gx + SW, gy + SH))
    scr.alpha_composite(crop)
    dev.paste(scr, (PAD + RIM + BEZ, PAD + RIM + BEZ), screen_mask())
    return dev


# ── 3D ────────────────────────────────────────────────────────────────────
F = 2600.0


def rot(yaw, pitch, roll):
    a, b, c = math.radians(pitch), math.radians(yaw), math.radians(roll)
    rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return rz @ ry @ rx


def project(pts, m, cx, cy, s):
    p = (m @ (pts * s).T).T
    z = p[:, 2]
    k = F / (F + z)
    return np.stack([cx + p[:, 0] * k, cy + p[:, 1] * k], axis=1)


def find_coeffs(dst, src):
    A, B = [], []
    for (x, y), (u, v) in zip(dst, src):
        A.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        A.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        B += [u, v]
    return np.linalg.solve(np.array(A, float), np.array(B, float))


def place_device(canvas, dev, cx, cy, s=1.0, yaw=0.0, pitch=0.0, roll=0.0,
                 alpha=1.0, dark=0.0, shadow=True):
    m = rot(yaw, pitch, roll)
    hw, hh = CW / 2, CH / 2
    front = np.array([[-hw, -hh, 0], [hw, -hh, 0], [hw, hh, 0], [-hw, hh, 0]], float)
    q = project(front, m, cx, cy, s)
    # The body's thickness: the back outline, a little behind.
    iw, ih = DW / 2 - 14, DH / 2 - 14
    back = np.array([[-iw, -ih, DEPTH], [iw, -ih, DEPTH], [iw, ih, DEPTH], [-iw, ih, DEPTH]], float)
    qb = project(back, m, cx, cy, s)
    x0 = int(math.floor(min(q[:, 0].min(), qb[:, 0].min()))) - 4
    y0 = int(math.floor(min(q[:, 1].min(), qb[:, 1].min()))) - 4
    x1 = int(math.ceil(max(q[:, 0].max(), qb[:, 0].max()))) + 4
    y1 = int(math.ceil(max(q[:, 1].max(), qb[:, 1].max()))) + 4
    bw, bh = x1 - x0, y1 - y0
    if bw <= 0 or bh <= 0:
        return
    # Shadow on the "table": the outline, blurred, pushed down.
    if shadow:
        sc = 4
        sm = Image.new("L", (W // sc, H // sc), 0)
        pts = [((x + 30 * s) / sc, (y + 70 * s) / sc) for x, y in q]
        ImageDraw.Draw(sm).polygon(pts, fill=int(255 * alpha * (0.30 + 0.3 * dark)))
        sm = sm.filter(ImageFilter.GaussianBlur(22)).resize((W, H), Image.BILINEAR)
        canvas.paste(Image.new("RGBA", (W, H), (25, 12, 4, 255) if dark < 0.5 else (0, 0, 0, 255)),
                     (0, 0), sm)
    # Body: the back outline (rounded like the front), dark titanium.
    bmask = cached("bmask", lambda: rmask(DW, DH, R_DEV))
    bsrc = [(0, 0), (DW, 0), (DW, DH), (0, DH)]
    bdst = [(x - x0, y - y0) for x, y in qb]
    body = bmask.transform((bw, bh), Image.PERSPECTIVE, find_coeffs(bdst, bsrc), Image.BILINEAR)
    edge = int(lerp(38, 70, abs(math.sin(math.radians(yaw)))))
    layer = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    layer.paste(Image.new("RGBA", (bw, bh), (edge + 30, edge + 26, edge + 20, int(255 * alpha))), (0, 0), body)
    # Front: perspective warp of the device image.
    src = [(0, 0), (CW, 0), (CW, CH), (0, CH)]
    dst = [(x - x0, y - y0) for x, y in q]
    coeffs = find_coeffs(dst, src)
    warped = dev.transform((bw, bh), Image.PERSPECTIVE, coeffs, Image.BICUBIC)
    if alpha < 1:
        warped.putalpha(warped.getchannel("A").point(lambda v: int(v * alpha)))
    layer.alpha_composite(warped)
    _paste_clip(canvas, layer, x0, y0)


def _paste_clip(canvas, layer, x0, y0):
    """alpha_composite that tolerates layers partly or wholly off canvas."""
    x0, y0 = int(x0), int(y0)
    l, t = max(0, -x0), max(0, -y0)
    r = min(layer.width, canvas.width - x0)
    b = min(layer.height, canvas.height - y0)
    if r <= l or b <= t:
        return
    sub = layer if (l, t, r, b) == (0, 0, layer.width, layer.height) else layer.crop((l, t, r, b))
    canvas.alpha_composite(sub, (x0 + l, y0 + t))


# ── Background ────────────────────────────────────────────────────────────
def glow(base, light, cy=0.42):
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt(((x - W / 2) / W) ** 2 + ((y - H * cy) / H) ** 2 * 0.55)
    k = np.clip(1 - d * 1.5, 0, 1) ** 2
    a = np.array(base, np.float32)
    b = np.array(light, np.float32)
    return a[None, None] * (1 - k[..., None]) + b[None, None] * k[..., None]


def backgrounds():
    return cached("bg", lambda: (glow(IVORY, (244, 222, 198)), glow(ESPRESSO, (82, 56, 32))))


def orb_sprite(r, color):
    def make():
        y, x = np.mgrid[-r:r, -r:r].astype(np.float32)
        d = np.sqrt(x * x + y * y) / r
        a = np.clip(1 - d, 0, 1) ** 1.6
        im = Image.new("RGBA", (2 * r, 2 * r), color + (0,))
        im.putalpha(Image.fromarray((a * 255).astype(np.uint8), "L"))
        return im
    return cached(("orb", r, color), make)


rng = random.Random(7)
ORBS = [dict(x=rng.uniform(0, W), y=rng.uniform(0, H), r=rng.choice([60, 90, 130, 170]),
             vx=rng.uniform(-14, 14), vy=rng.uniform(-30, -8), a=rng.uniform(0.25, 0.6),
             ph=rng.uniform(0, 6.28)) for _ in range(16)]
COVERS = [dict(i=i, x=rng.uniform(-60, W - 200), y=rng.uniform(-100, H), s=rng.choice([230, 280, 330]),
               vy=rng.uniform(-24, -10), rot=rng.uniform(-14, 14)) for i in range(1, 8)]


def cover_sprite(i, s):
    def make():
        im = Image.open(f"{ART}/{i}.jpg").convert("RGB")
        w, h = im.size
        m = min(w, h)
        im = im.crop(((w - m) // 2, (h - m) // 2, (w + m) // 2, (h + m) // 2)).resize((s, s), Image.LANCZOS)
        im = im.filter(ImageFilter.GaussianBlur(7)).convert("RGBA")
        im.putalpha(rmask(s, s, s // 7))
        return im
    return cached(("cover", i, s), make)


def background(t, dark, covers=1.0):
    bl, bd = backgrounds()
    arr = bl * (1 - dark) + bd * dark
    c = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    # Blurred album art drifting far behind.
    if covers > 0:
        for cv in COVERS:
            y = (cv["y"] + cv["vy"] * t) % (H + 500) - 400
            sp = cover_sprite(cv["i"], cv["s"]).rotate(cv["rot"], expand=True, resample=Image.BICUBIC)
            a = sp.getchannel("A").point(lambda v: int(v * covers * lerp(0.15, 0.14, dark)))
            sp = sp.copy()
            sp.putalpha(a)
            _paste_clip(c, sp, int(cv["x"]), int(y))
    # Warm light orbs (bokeh).
    col = lerpc((255, 196, 140), (230, 180, 100), dark)
    for o in ORBS:
        x = (o["x"] + o["vx"] * t) % (W + 400) - 200
        y = (o["y"] + o["vy"] * t) % (H + 400) - 200
        sp = orb_sprite(o["r"], col)
        a = o["a"] * (0.55 + 0.45 * math.sin(t * 0.9 + o["ph"])) * lerp(0.55, 0.45, dark)
        sp2 = sp.copy()
        sp2.putalpha(sp.getchannel("A").point(lambda v: int(v * a)))
        _paste_clip(c, sp2, int(x - o["r"]), int(y - o["r"]))
    return c


def post(img, t):
    """Vignette and film grain."""
    def vig():
        y, x = np.mgrid[0:H, 0:W].astype(np.float32)
        d = np.sqrt(((x - W / 2) / (W * 0.75)) ** 2 + ((y - H / 2) / (H * 0.75)) ** 2)
        return (1 - np.clip(d - 0.55, 0, 1) * 0.55)[..., None].astype(np.float32)
    v = cached("vig", vig)
    grains = cached("grain", lambda: [np.random.default_rng(i).normal(0, GRAIN, (H, W, 1)).astype(np.float32)
                                      for i in range(6)])
    a = np.asarray(img.convert("RGB"), np.float32)
    a = a * v + grains[int(t * FPS) % 6]
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGB")


# ── Text ──────────────────────────────────────────────────────────────────
def text_img(txt, f, color):
    def make():
        # One height and baseline for every word in a font, so words
        # line up when set side by side.
        d0 = ImageDraw.Draw(Image.new("L", (1, 1)))
        l, _, r, _ = d0.textbbox((0, 0), txt, font=f)
        asc, desc = f.getmetrics()
        im = Image.new("RGBA", (r - l + 20, asc + desc + 20), color + (0,))
        ImageDraw.Draw(im).text((10 - l, 10), txt, font=f, fill=color + (255,))
        return im
    return cached(("txt", txt, f.path, f.size, color), make)


def paste_alpha(c, im, x, y, a):
    if a <= 0.01:
        return
    if a < 0.999:
        im = im.copy()
        im.putalpha(im.getchannel("A").point(lambda v: int(v * a)))
    _paste_clip(c, im, int(x), int(y))


def kinetic_title(c, title, t, out_t, y, color, size=None, cx=None, maxw=None):
    """Words rise in one after another; at the end they lift away."""
    size = size or int(92 * TS)
    cx = TX if cx is None else cx
    maxw = maxw or TW
    f = font(SCRIPT, size)
    words = title.split(" ")
    ims = [text_img(w, f, color) for w in words]
    space = f.size * 0.28
    total = sum(i.width - 20 for i in ims) + space * (len(ims) - 1)
    if total > maxw and size > 48:
        return kinetic_title(c, title, t, out_t, y, color, size - 4, cx, maxw)
    x = cx - total / 2
    for k, im in enumerate(ims):
        p = ease_back((t - 0.12 * k) / 0.55, 1.2)
        q = ease(out_t / 0.35) if out_t > 0 else 0
        a = clamp((t - 0.12 * k) / 0.35) * (1 - q)
        dy = (1 - p) * 60 - q * 40
        paste_alpha(c, im, x - 10, y + dy, a)
        x += im.width - 20 + space


def line(c, txt, t, out_t, y, f, color, delay=0.45, tracking=0, cx=None, maxw=None):
    a = clamp((t - delay) / 0.5) * (1 - ease(out_t / 0.3))
    if a <= 0:
        return
    cx = W / 2 if cx is None else cx
    maxw = maxw or W - 80
    d0 = ImageDraw.Draw(Image.new("L", (1, 1)))
    while f.size > 18 and d0.textlength(txt, font=f) + tracking * len(txt) > maxw:
        f = font(f.path, f.size - 2)
    if tracking:
        txt2 = txt
        im = text_img(txt2, f, color)
        # letter-spaced: draw char by char
        d0 = ImageDraw.Draw(Image.new("L", (1, 1)))
        ws = [d0.textlength(ch, font=f) for ch in txt]
        tw = sum(ws) + tracking * (len(txt) - 1)
        im = Image.new("RGBA", (int(tw) + 20, f.size + 30), color + (0,))
        d = ImageDraw.Draw(im)
        x = 10
        for ch, w_ in zip(txt, ws):
            d.text((x, 8), ch, font=f, fill=color + (255,))
            x += w_ + tracking
    else:
        im = text_img(txt, f, color)
    dy = (1 - ease((t - delay) / 0.5)) * 24
    paste_alpha(c, im, cx - im.width / 2, y + dy, a)


def chip(c, txt, t, out_t, y, color):
    a = clamp(t / 0.4) * (1 - ease(out_t / 0.3))
    if a <= 0:
        return
    f = font(SANS_M, int(24 * TS))
    d0 = ImageDraw.Draw(Image.new("L", (1, 1)))
    tr = 5
    ws = [d0.textlength(ch, font=f) for ch in txt]
    tw = sum(ws) + tr * (len(txt) - 1)
    w, h = int(tw + 52 * TS), int(50 * TS)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((1, 1, w - 2, h - 2), h // 2, outline=color + (200,), width=2)
    x = 26 * TS
    for ch, w_ in zip(txt, ws):
        d.text((x, 12 * TS), ch, font=f, fill=color + (255,))
        x += w_ + tr
    s = 0.8 + 0.2 * ease_back(t / 0.5)
    im = im.resize((max(1, int(w * s)), max(1, int(h * s))), Image.LANCZOS)
    paste_alpha(c, im, TX - im.width / 2, y + (h - im.height) / 2, a)


# ── Sequences and touches ─────────────────────────────────────────────────
TOUCH = json.load(open(f"{SHOTS}/touches.json"))


def frames_of(name, n):
    return [f"{name}_{i:03d}" for i in range(n)]


class Seq:
    """Frames of the app played at fps from start (scene time), with the
    finger drawn from touches.json."""

    def __init__(self, name, n, fps, start=0.0, touch=None, after=None):
        self.f = frames_of(name, n)
        self.fps, self.start = fps, start
        self.touch = TOUCH.get(touch) if touch else None
        self.after = after

    def idx(self, t):
        return int((t - self.start) * self.fps)

    def at(self, t):
        i = self.idx(t)
        if i >= len(self.f) and self.after:
            name = self.after
        else:
            name = self.f[min(max(i, 0), len(self.f) - 1)]
        fingers, ripples = [], []
        tc = self.touch
        if tc:
            if "drag" in tc:
                pts, up = tc["drag"], tc["up"]
                lead = 0.35
                if i < 0:
                    a = clamp(1 + (t - self.start) / lead)
                    x, y = pts[0]
                    fingers.append((x * K, y * K, a, False))
                elif i < up:
                    k = min(i, len(pts) - 1)
                    x, y = pts[k]
                    fingers.append((x * K, y * K, 1.0, True))
                else:
                    x, y = pts[-1]
                    a = 1 - clamp((t - self.start - up / self.fps) / 0.3)
                    if a > 0:
                        fingers.append((x * K, y * K, a, False))
            for (x, y, k) in ([tc["tap"] + [0]] if "tap" in tc else tc.get("taps", [])):
                tt = self.start + k / self.fps
                dt = t - tt
                if -0.4 < dt < 0.35:
                    a = clamp((dt + 0.4) / 0.2) * (1 - clamp((dt - 0.1) / 0.25))
                    fingers.append((x * K, y * K, a, -0.06 < dt < 0.12))
                if 0 <= dt < 0.55:
                    ripples.append((x * K, y * K, dt / 0.55))
        return name, fingers, ripples

    def taps(self):
        tc = self.touch or {}
        out = [self.start + k / self.fps for (_, _, k) in ([tc["tap"] + [0]] if "tap" in tc else tc.get("taps", []))]
        if "drag" in tc:
            out.append(self.start)
        return out


class Still:
    def __init__(self, name):
        self.name = name

    def at(self, t):
        return self.name, [], []

    def taps(self):
        return []


class Chain:
    """Several screen sources one after another: [(until, source), ...]."""

    def __init__(self, parts):
        self.parts = parts

    def at(self, t):
        for until, src in self.parts:
            if t < until:
                return src.at(t)
        return self.parts[-1][1].at(t)

    def taps(self):
        return [x for _, s in self.parts for x in s.taps()]


# ── Scenes ────────────────────────────────────────────────────────────────
def sway(t, amp=6.0, sp=0.55, ph=0.0):
    return amp * math.sin(t * sp + ph)


SCENES = []  # filled below: dict(beats, dark, chip, title, sub, screen, motion)


def S(beats, chip_, title, sub, screen, motion, dark=0.0, dark_ui=False):
    SCENES.append(dict(beats=beats, dark=dark, chip=chip_, title=title, sub=sub,
                       screen=screen, motion=motion, dark_ui=dark_ui))


def m_rise(t):  # rises from below, tilted, then sways
    p = ease(t / 1.1)
    return dict(cy=PCY - 10 + (1 - p) * H * 0.38, yaw=lerp(-24, 0, p) + sway(t, 5), pitch=lerp(28, 4, p),
                roll=lerp(-8, 0, p), s=lerp(0.86, 0.94, p))


def m_float(yaw0=10, yaw1=-6, s0=0.92, s1=0.96):
    def f(t, dur):
        p = ease_io(t / dur)
        return dict(cy=PCY + math.sin(t * 1.3) * 10 * PS, yaw=lerp(yaw0, yaw1, p), pitch=4 + sway(t, 2, 0.8),
                    roll=sway(t, 1.2, 0.6), s=lerp(s0, s1, p))
    return f


def m_flat(s=0.95):
    def f(t, dur):
        return dict(cy=PCY + math.sin(t * 1.3) * 8 * PS, yaw=sway(t, 3, 0.5), pitch=2, roll=0, s=s)
    return f


S(4, None, None, None, None, None, dark=1.0)  # intro (drawn specially)
S(5, "LIBRARY", "Your music, kept beautifully", "Arijit, KK, Pritam and more, in one warm place",
  Seq("scroll", 30, 25, start=0.9, touch="scroll"), lambda t, d: m_rise(t))
S(4, "COLLECTIONS", "Glide through your collections", "History, Favorites and playlists, one swipe apart",
  Seq("slider", 26, 20, start=0.9, touch="slider"), m_float(-12, 6))
S(4, "SEARCH", "Find any song in a heartbeat", "A singer, a film, a feeling",
  Still("search"), m_float(14, -8, 0.9, 1.0))
S(6, "THE PLAYER", "A record player in your pocket", "Swipe the record, and the next song spins in",
  Seq("swap", 44, 16, start=1.1, touch="swap"), m_flat(0.96))
S(4, "DETAILS", "Every song, at a glance", "Its label, release and length, on a turning record",
  Seq("details", 26, 20, start=0.5, after="details"), m_float(-10, 8))
S(6, "ACTIONS", "Queue it. File it. One sweep.", "Every action, a gesture away",
  Chain([(2.6, Seq("swipe", 24, 24, start=0.8, touch="swipe", after="actions")),
         (99, Seq("circle", 22, 20, start=3.1, touch="circle", after="circle"))]),
  m_flat(0.96))
S(5, "NEW", "Settings, reimagined", "Every gesture acts itself out",
  Seq("set_open", 40, 16, start=0.5), m_float(12, -4))
S(5, "SOUND", "Sound, tuned to you", "Adaptive, High or Low, in a single glide",
  Seq("set_quality", 35, 12, start=0.6, touch="set_quality"), m_flat(0.96))
S(4, "GESTURES", "Your gestures, your rules", "Silence any swipe with one touch",
  Seq("set_gesture", 29, 12, start=0.5, touch="set_gesture"), m_float(-8, 4))
S(5, "UPDATES", "Updates that arrive quietly", "Checked, downloaded and ready, while you listen",
  Seq("set_update", 56, 15, start=0.4, touch="set_update"), m_float(8, -6))
S(5, "NIGHT", "Golden by night", "A warm dark theme for late listening",
  Chain([(2.4, Still("home")), (99, Still("player_dark"))]), m_float(-10, 10), dark=1.0)
S(7, None, None, None, None, None, dark=1.0)  # finale

t_ = 0.0
for sc in SCENES:
    sc["t0"] = t_
    sc["dur"] = sc["beats"] * BEAT
    t_ += sc["dur"]
DUR = t_
N = int(round(DUR * FPS))
XF = 0.5  # transition length


def night_screen(t):
    """Home turns from day to night with a circular wipe, then the player."""
    if t < 1.0:
        return screen_img("home"), False
    if t < 2.4:
        p = ease_io((t - 1.0) / 0.9)
        a = screen_img("home")
        b = screen_img("home_dark")
        m = Image.new("L", (SW, SH), 0)
        r = p * 1.6 * SH
        ImageDraw.Draw(m).ellipse((SW - 40 - r, 60 - r, SW - 40 + r, 60 + r), fill=255)
        out = a.copy()
        out.paste(b, (0, 0), m.filter(ImageFilter.GaussianBlur(6)))
        return out, p > 0.5
    return screen_img("player_dark"), True


def scene_device(sc, lt):
    if sc["title"] == "Golden by night":
        scr, dark_ui = night_screen(lt)
        return build_device(scr, dark_ui, glare_shift=lt * 0.08), []
    name, fingers, ripples = sc["screen"].at(lt)
    scr = draw_touch(screen_img(name), fingers, ripples)
    return scr, (name, fingers, ripples)


def draw_phone_scene(c, sc, lt, enter, leave, dark):
    """The scene's phone and words. enter/leave: 0..1 transition progress."""
    mot = sc["motion"](lt, sc["dur"])
    cx = PCX
    cy = mot["cy"]
    yaw, pitch, roll, s = mot["yaw"], mot["pitch"], mot["roll"], mot["s"] * PS
    alpha = 1.0
    if enter < 1:
        p = ease_io(enter)
        cx += (1 - p) * max(1000, W * 0.75)
        yaw += (1 - p) * -38
        s *= lerp(0.9, 1, p)
    if leave > 0:
        p = ease_io(leave)
        cx -= p * max(1000, W * 0.75)
        yaw += p * 38
        s *= lerp(1, 0.9, p)
    if sc["title"] == "Golden by night":
        scr, dark_ui = night_screen(lt)
        dev = build_device(scr, dark_ui, glare_shift=yaw / 60 + lt * 0.05)
    else:
        name, fingers, ripples = sc["screen"].at(lt)
        scr = draw_touch(screen_img(name), fingers, ripples)
        dev = build_device(scr, name.endswith("_dark"), glare_shift=yaw / 60 + lt * 0.05)
    place_device(c, dev, cx, cy, s * 0.98, yaw, pitch, roll, alpha, dark)
    # Words.
    out_t = max(0.0, lt - (sc["dur"] - 0.4))
    col = lerpc(COPPER, GOLD, dark)
    mute = lerpc((118, 82, 58), (214, 190, 150), dark)
    if sc["chip"]:
        chip(c, sc["chip"], lt - 0.05, out_t, LAY["chip"], col)
    kinetic_title(c, sc["title"], lt - 0.15, out_t, LAY["title"], col)
    line(c, sc["sub"], lt, out_t, LAY["sub"], font(SANS, int(36 * TS)), mute, cx=TX, maxw=TW)


LOGO = None


def logo_img(size):
    def make():
        im = Image.open(f"{REPO}/assets/images/noor_sun_logo.png").convert("RGBA")
        return im.resize((size, size), Image.LANCZOS)
    return cached(("logo", size), make)


def logo_glow(size):
    def make():
        im = logo_img(size)
        g = Image.new("RGBA", (size * 2, size * 2), (0, 0, 0, 0))
        g.alpha_composite(im, (size // 2, size // 2))
        g = g.filter(ImageFilter.GaussianBlur(size / 7))
        return g
    return cached(("logoglow", size), make)


def draw_logo(c, cx, cy, size, a, spin, glow_a=0.0):
    size = int(size)
    if glow_a > 0:
        g = logo_glow(size)
        paste_alpha(c, g, cx - size, cy - size, a * glow_a)
    im = logo_img(size).rotate(spin, resample=Image.BICUBIC)
    paste_alpha(c, im, cx - size / 2, cy - size / 2, a)


def draw_intro(c, t, out):
    a = 1 - ease(out)
    # Light rays behind the logo.
    rays = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(rays)
    cx, cy = W / 2, H / 2 - 200 * TS
    for k in range(14):
        ang = math.radians(k * 360 / 14 + t * 9)
        x2, y2 = cx + math.cos(ang) * 2200, cy + math.sin(ang) * 2200
        ang2 = ang + math.radians(5)
        x3, y3 = cx + math.cos(ang2) * 2200, cy + math.sin(ang2) * 2200
        d.polygon([(cx, cy), (x2, y2), (x3, y3)], fill=GOLD + (int(26 * ease(t / 1.5) * a),))
    rays = rays.filter(ImageFilter.GaussianBlur(10))
    c.alpha_composite(rays)
    p = ease_back(t / 1.2, 1.1)
    draw_logo(c, cx, cy, (120 + 180 * p) * TS, clamp(t / 0.6) * a, -t * 25 + (1 - p) * 140, glow_a=0.9)
    # Letters of "Noor", one by one.
    f = font(SCRIPT, int(220 * TS))
    letters = "Noor"
    ims = [text_img(ch, f, GOLD) for ch in letters]
    total = sum(i.width - 20 for i in ims)
    x = (W - total) / 2
    for k, im in enumerate(ims):
        q = ease_back((t - 0.7 - 0.13 * k) / 0.6, 1.3)
        al = clamp((t - 0.7 - 0.13 * k) / 0.3) * a
        paste_alpha(c, im, x - 10, H / 2 - 30 * TS + (1 - q) * 80, al)
        x += im.width - 20
    line(c, "MUSIC IN A WARM LIGHT", t, out * 0.3, H / 2 + 270 * TS, font(SANS_M, int(34 * TS)), GOLD,
         delay=1.6, tracking=9)


FINALE_SCREENS = ["home_dark", "player_dark", "set_open_039"]


def draw_finale(c, t, enter):
    p = ease(t / 1.4)
    e = ease_io(enter)
    # Three phones fanned out.
    specs = [(-1, "home_dark", 22), (1, "set_open_039", -22), (0, "player_dark", 0)]
    for side, name, yaw in specs:
        q = ease_back((t - 0.15 * abs(side)) / 1.3, 1.0)
        cx = W * LAY["f_pcx"] + side * lerp(0, LAY["f_spread"], q) + (1 - e) * max(1000, W * 0.75)
        cy = LAY["f_pcy"] + (abs(side) * 40 + math.sin(t * 1.2 + side) * 8) * LAY["f_ps"]
        s = (0.62 if side else 0.68) * LAY["f_ps"]
        dev = build_device(screen_img(name), name.endswith("_dark"), glare_shift=yaw / 60 + t * 0.04)
        place_device(c, dev, cx, cy, s, yaw * q + sway(t, 3, 0.6, side), 6, side * -4 * q, 1.0, 1.0)
    # Logo and words above.
    ftx = W * LAY["f_tx"]
    draw_logo(c, ftx, LAY["f_logo"], 150 * TS * (0.7 + 0.3 * ease_back(t / 1.0)), clamp(t / 0.6), -t * 12, glow_a=0.8)
    f = font(SCRIPT, int(150 * TS))
    im = text_img("Noor", f, GOLD)
    paste_alpha(c, im, ftx - im.width / 2, LAY["f_name"] + (1 - ease((t - 0.3) / 0.7)) * 40, clamp((t - 0.3) / 0.5))
    line(c, "MUSIC IN A WARM LIGHT", t, 0, LAY["f_tag"], font(SANS_M, int(30 * TS)), GOLD, delay=0.9,
         tracking=8, cx=ftx)
    line(c, "Free on Android and Windows", t, 0, LAY["f_bottom"], font(SERIF, int(52 * TS)), CREAM, delay=1.6,
         cx=ftx)


def frame(n):
    t = n / FPS
    i = max(k for k, sc in enumerate(SCENES) if sc["t0"] <= t + 1e-9)
    sc = SCENES[i]
    lt = t - sc["t0"]
    # Background darkness: blend across the cut.
    dark = sc["dark"]
    nxt = SCENES[i + 1] if i + 1 < len(SCENES) else None
    if nxt and lt > sc["dur"] - XF / 2:
        dark = lerp(sc["dark"], nxt["dark"], ease_io((lt - (sc["dur"] - XF / 2)) / XF))
    elif i > 0 and lt < XF / 2:
        prev = SCENES[i - 1]
        dark = lerp(prev["dark"], sc["dark"], ease_io((lt + XF / 2) / XF))
    if sc["title"] == "Golden by night":
        dark = ease_io((lt - 1.0) / 1.0)
    c = background(t, dark, covers=0.0 if i == 0 else 1.0)

    def draw(k, ltk, enter, leave):
        s = SCENES[k]
        if k == 0:
            draw_intro(c, ltk, leave)
        elif k == len(SCENES) - 1:
            draw_finale(c, ltk, enter)
        else:
            draw_phone_scene(c, s, ltk, enter, leave, dark)

    enter = 1.0 if i == 0 else clamp((lt + XF / 2) / XF)
    leave = 0.0 if nxt is None else clamp((lt - (sc["dur"] - XF / 2)) / XF)
    # The outgoing scene still on its way out (first half of the cut).
    if i > 0 and lt < XF / 2:
        prev = SCENES[i - 1]
        draw(i - 1, prev["dur"] + lt, 1.0, clamp((prev["dur"] + lt - (prev["dur"] - XF / 2)) / XF))
    draw(i, lt, enter, leave)
    # The incoming one already arriving (second half).
    if nxt is not None and lt > sc["dur"] - XF / 2:
        draw(i + 1, lt - sc["dur"], clamp((lt - sc["dur"] + XF / 2) / XF), 0.0)
    img = post(c, t)
    # Fade from and to black.
    if t < 0.4:
        img = Image.blend(Image.new("RGB", img.size, (0, 0, 0)), img, t / 0.4)
    if t > DUR - 0.8:
        img = Image.blend(img, Image.new("RGB", img.size, (0, 0, 0)), (t - (DUR - 0.8)) / 0.8)
    return img


def render(n):
    frame(n).save(os.path.join(FR, f"f_{n:05d}.png"), compress_level=1)
    return n


# ── Music ─────────────────────────────────────────────────────────────────
def music(path):
    sr = 44100
    n = int(sr * DUR)
    tt = np.arange(n) / sr
    out = np.zeros(n)
    rngm = np.random.default_rng(3)

    def hz(m):
        return 440 * 2 ** ((m - 69) / 12)

    def add(at, sig, gain=1.0):
        a = int(at * sr)
        if a >= n:
            return
        b = min(n, a + len(sig))
        out[a:b] += sig[: b - a] * gain

    chords = [[53, 57, 60, 64], [48, 55, 60, 64], [45, 52, 55, 60], [43, 50, 55, 59]]
    bar = 4 * BEAT
    nbars = int(math.ceil(DUR / bar))
    for k in range(nbars):
        ch = chords[k % 4]
        L = int((bar + 1.0) * sr)
        s = np.arange(L) / sr
        env = np.minimum(1, s / 0.8) * np.exp(-np.maximum(0, s - bar) * 3)
        sig = np.zeros(L)
        for m in ch:
            f = hz(m)
            for det in (-0.15, 0.15):
                sig += 0.03 * np.sin(2 * np.pi * (f + det) * s)
        sig += 0.075 * np.sin(2 * np.pi * hz(ch[0] - 12) * s)
        add(k * bar, sig * env)
    # Arpeggio, eighth notes, from bar 1.
    step = BEAT / 2
    for k in range(int(DUR / step)):
        t0 = k * step
        if t0 < bar:
            continue
        ch = chords[int(t0 // bar) % 4]
        m = ch[[0, 1, 2, 3, 2, 1, 3, 2][k % 8]] + 12 + (12 if t0 > DUR * 0.55 and k % 4 == 3 else 0)
        L = int(1.0 * sr)
        s = np.arange(L) / sr
        env = np.exp(-s * 5) * np.minimum(1, s / 0.004)
        f = hz(m)
        add(t0, (np.sin(2 * np.pi * f * s) + 0.25 * np.sin(4 * np.pi * f * s)) * env, 0.045)
    # Drums from bar 1: kick on 1 and 3, a soft clap on 2 and 4, hats.
    L = int(0.5 * sr)
    s = np.arange(L) / sr
    kick = np.sin(2 * np.pi * (45 * s + 90 * (1 - np.exp(-s * 30)) / 30)) * np.exp(-s * 9)
    noise = rngm.normal(0, 1, L)
    clap = (noise - np.convolve(noise, np.ones(8) / 8, "same")) * np.exp(-s * 22)
    hat = np.diff(noise, prepend=0) * np.exp(-s * 60)
    nb = int(DUR / BEAT)
    for b in range(nb):
        t0 = b * BEAT
        if t0 < bar or t0 > DUR - 7 * BEAT:
            continue
        if b % 2 == 0:
            add(t0, kick, 0.28)
        else:
            add(t0, clap, 0.05)
        add(t0, hat, 0.018)
        add(t0 + BEAT / 2, hat, 0.012)
    # Whooshes on the cuts, clicks on the taps, a boom for the finale.
    for k, sc in enumerate(SCENES[1:], 1):
        tcut = sc["t0"]
        Lw = int(0.7 * sr)
        sw = np.arange(Lw) / sr
        nz = rngm.normal(0, 1, Lw)
        nz = np.convolve(nz, np.ones(6) / 6, "same")
        envw = np.sin(np.pi * sw / 0.7) ** 2
        add(tcut - 0.35, nz * envw, 0.05)
        if sc["screen"] is not None:
            for tp in sc["screen"].taps():
                Lc = int(0.05 * sr)
                sc_ = np.arange(Lc) / sr
                click = np.sin(2 * np.pi * 2200 * sc_) * np.exp(-sc_ * 160)
                add(tcut + tp, click, 0.12)
    fin = SCENES[-1]["t0"]
    Lb = int(3.5 * sr)
    sb = np.arange(Lb) / sr
    add(fin, np.sin(2 * np.pi * (38 * sb)) * np.exp(-sb * 1.6), 0.35)
    # Gentle echo, fades, stereo.
    d = int(0.31 * sr)
    for _ in range(3):
        out[d:] += out[:-d] * 0.25
    out *= np.minimum(1, tt / 1.0) * np.minimum(1, (DUR - tt) / 2.5)
    out /= np.max(np.abs(out)) * 1.12
    st = np.stack([out, np.roll(out, 280)], axis=1)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((st * 32767).astype(np.int16).tobytes())


if __name__ == "__main__":
    only = os.environ.get("ONLY")
    if not only:
        music(os.path.join(OUT, "music.wav"))
    todo = [int(x) for x in only.split(",")] if only else list(range(N))
    with Pool(int(os.environ.get("JOBS", "4"))) as p:
        for k in p.imap_unordered(render, todo, chunksize=8):
            if k % 120 == 0:
                print(k, flush=True)
    print("frames:", N, "duration:", DUR)
