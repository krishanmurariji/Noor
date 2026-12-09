"""Noor promo: 30 s, 1080x1920, 30 fps, from the app's own screens.

Usage: python3 render.py <repo> <outdir>
Writes <outdir>/frames/f_00000.png ... and <outdir>/music.wav
"""
import math
import os
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO, OUT = sys.argv[1], sys.argv[2]
FR = os.path.join(OUT, "frames")
os.makedirs(FR, exist_ok=True)

W, H, FPS, DUR = 1080, 1920, 30, 30.0
N = int(DUR * FPS)

IVORY = (253, 249, 243)
COPPER = (142, 74, 39)
ESPRESSO = (31, 25, 20)
GOLD = (216, 176, 106)

MF = "/opt/fl/flutter/bin/cache/artifacts/material_fonts"
SCRIPT = f"{REPO}/assets/fonts/DancingScript-Bold.ttf"
SERIF = f"{REPO}/assets/fonts/CormorantGaramond-Bold.ttf"
SANS = f"{MF}/Roboto-Regular.ttf"
SANS_M = f"{MF}/Roboto-Medium.ttf"

_fonts = {}


def font(path, size):
    k = (path, size)
    if k not in _fonts:
        _fonts[k] = ImageFont.truetype(path, size)
    return _fonts[k]


def ease(x):  # easeOutCubic
    x = min(max(x, 0.0), 1.0)
    return 1 - (1 - x) ** 3


def ease_io(x):
    x = min(max(x, 0.0), 1.0)
    return 3 * x * x - 2 * x * x * x


def lerp(a, b, t):
    return a + (b - a) * t


def lerpc(a, b, t):
    return tuple(int(lerp(a[i], b[i], t)) for i in range(3))


# ── Backgrounds: a soft warm glow ─────────────────────────────────────────
def glow_bg(base, glow, cy=0.38):
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt(((x - W / 2) / W) ** 2 + ((y - H * cy) / H) ** 2 * 0.6)
    k = np.clip(1 - d * 1.6, 0, 1) ** 2
    a = np.array(base, np.float32)
    b = np.array(glow, np.float32)
    img = a[None, None, :] * (1 - k[..., None]) + b[None, None, :] * k[..., None]
    return img


BG_L = glow_bg(IVORY, (246, 226, 205))
BG_D = glow_bg(ESPRESSO, (74, 52, 32))


def background(dark):
    img = BG_L * (1 - dark) + BG_D * dark
    return Image.fromarray(img.astype(np.uint8), "RGB")


# ── The phone ─────────────────────────────────────────────────────────────
PW, PH = 640, 1387  # screen size inside the phone
BEZ = 16
RAD = 70
_screens = {}


def screen(path):
    if path not in _screens:
        im = Image.open(path).convert("RGB").resize((PW, PH), Image.LANCZOS)
        _screens[path] = im
    return _screens[path]


def _rounded_mask(w, h, r):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w - 1, h - 1), r, fill=255)
    return m


MASK_S = _rounded_mask(PW, PH, RAD - BEZ)
FW, FH = PW + 2 * BEZ, PH + 2 * BEZ
MASK_F = _rounded_mask(FW, FH, RAD)
_shadow = Image.new("L", (FW + 200, FH + 200), 0)
ImageDraw.Draw(_shadow).rounded_rectangle((100, 130, 100 + FW, 130 + FH), RAD, fill=120)
SHADOW = _shadow.filter(ImageFilter.GaussianBlur(40))


def phone(img, dark_frame=False):
    """The screenshot in a slim dark phone frame (RGBA)."""
    f = Image.new("RGBA", (FW, FH), (0, 0, 0, 0))
    body = Image.new("RGBA", (FW, FH), (24, 20, 17, 255))
    f.paste(body, (0, 0), MASK_F)
    s = img.convert("RGBA")
    f.paste(s, (BEZ, BEZ), MASK_S)
    return f


def place_phone(canvas, ph, cx, top, scale=1.0, alpha=1.0, dark=0.0):
    if scale != 1.0:
        ph = ph.resize((int(FW * scale), int(FH * scale)), Image.LANCZOS)
    w, h = ph.size
    x = int(cx - w / 2)
    y = int(top)
    sh = SHADOW
    if scale != 1.0:
        sh = sh.resize((int(sh.width * scale), int(sh.height * scale)))
    sh_col = Image.new("RGBA", sh.size, (60, 30, 10, 255) if dark < 0.5 else (0, 0, 0, 255))
    a = sh.point(lambda v: int(v * alpha * (0.55 + 0.6 * dark)))
    canvas.paste(sh_col, (x - int(100 * scale), y - int(100 * scale)), a)
    if alpha < 1:
        ph = ph.copy()
        ph.putalpha(ph.getchannel("A").point(lambda v: int(v * alpha)))
    canvas.paste(ph, (x, y), ph)


# ── Text ──────────────────────────────────────────────────────────────────
def text_center(canvas, txt, y, f, color, alpha=1.0, dy=0.0, tracking=0):
    if alpha <= 0:
        return
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    if tracking:
        widths = [d.textlength(ch, font=f) for ch in txt]
        total = sum(widths) + tracking * (len(txt) - 1)
        x = (W - total) / 2
        for ch, w_ in zip(txt, widths):
            d.text((x, y + dy), ch, font=f, fill=color + (int(255 * alpha),))
            x += w_ + tracking
    else:
        w_ = d.textlength(txt, font=f)
        d.text(((W - w_) / 2, y + dy), txt, font=f, fill=color + (int(255 * alpha),))
    canvas.alpha_composite(layer)


def caption(canvas, title, sub, t, dark=0.0, y=118):
    """Title in the script face and a line under it, rising in."""
    a = ease(t / 0.5)
    col = lerpc(COPPER, GOLD, dark)
    mute = lerpc((120, 84, 60), (200, 176, 140), dark)
    size = 92
    while size > 50 and ImageDraw.Draw(canvas).textlength(title, font=font(SCRIPT, size)) > W - 120:
        size -= 2
    text_center(canvas, title, y + (92 - size) * 0.5, font(SCRIPT, size), col, a, (1 - a) * 30)
    if sub:
        a2 = ease((t - 0.18) / 0.5)
        text_center(canvas, sub, y + 128, font(SANS, 38), mute, a2, (1 - a2) * 24)


def rule(canvas, y, color, alpha, width=260):
    if alpha <= 0:
        return
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    c = color + (int(160 * alpha),)
    d.line((W / 2 - width / 2 - 40, y, W / 2 - 40, y), fill=c, width=2)
    d.line((W / 2 + 40, y, W / 2 + width / 2 + 40, y), fill=c, width=2)
    d.ellipse((W / 2 - 6, y - 6, W / 2 + 6, y + 6), outline=c, width=2)
    canvas.alpha_composite(layer)


# ── Assets ────────────────────────────────────────────────────────────────
RB = f"{REPO}/build/readme"
WS = f"{REPO}/website/assets/screens"
LOGO = Image.open(f"{REPO}/assets/images/noor_sun_logo.png").convert("RGBA")
SWAP = [f"{RB}/swap_{i:03d}.png" for i in range(44)]
SLIDER = [f"{RB}/slider_{i:03d}.png" for i in range(26)]
CIRCLE = [f"{RB}/circle_{i:03d}.png" for i in range(22)]

_phones = {}


def ph(path):
    if path not in _phones:
        _phones[path] = phone(screen(path))
    return _phones[path]


def seq(frames, t, fps):
    i = min(int(t * fps), len(frames) - 1)
    return ph(frames[max(i, 0)])


def logo(canvas, cx, cy, size, alpha=1.0, spin=0.0):
    im = LOGO.resize((int(size), int(size)), Image.LANCZOS)
    if spin:
        im = im.rotate(spin, resample=Image.BICUBIC)
    if alpha < 1:
        im.putalpha(im.getchannel("A").point(lambda v: int(v * alpha)))
    canvas.alpha_composite(im, (int(cx - size / 2), int(cy - size / 2)))


PHONE_TOP = 430


def float_y(t):
    return math.sin(t * 1.6) * 8


# ── Scenes: (start, end, draw(canvas, local_t, dark)) ─────────────────────
def s_intro(c, t, _):
    a = ease(t / 1.0)
    logo(c, W / 2, 760, lerp(220, 300, ease(t / 2.5)), a, spin=-t * 12)
    text_center(c, "Noor", 930, font(SCRIPT, 210), COPPER, ease((t - 0.4) / 0.8),
                (1 - ease((t - 0.4) / 0.8)) * 40)
    rule(c, 1210, COPPER, ease((t - 0.9) / 0.6))
    text_center(c, "MUSIC IN A WARM LIGHT", 1250, font(SANS_M, 34), COPPER,
                ease((t - 1.1) / 0.7), 0, tracking=7)


def phone_scene(c, t, img, title, sub, dark=0.0, rise=True):
    caption(c, title, sub, t, dark)
    r = ease(t / 0.7) if rise else 1.0
    place_phone(c, img, W / 2, PHONE_TOP + (1 - r) * 260 + float_y(t), 0.98,
                alpha=r, dark=dark)


def s_home(c, t, d):
    phone_scene(c, t, ph(f"{RB}/home.png"), "Your music, kept beautifully",
                "History, favorites and playlists, at a glance")


def s_slider(c, t, d):
    phone_scene(c, t, seq(SLIDER, t - 0.4, 12), "Glide through your collections",
                "One swipe between History, Favorites and more", rise=False)


def s_swap(c, t, d):
    img = seq(SWAP, t - 0.5, 16) if t > 0.5 else ph(SWAP[0])
    phone_scene(c, t, img, "A record player in your pocket",
                "Swipe the record, and the next song spins in", rise=False)


def s_actions(c, t, d):
    img = ph(f"{RB}/actions.png") if t < 1.3 else seq(CIRCLE, t - 1.3, 14)
    phone_scene(c, t, img, "Queue it. File it. One sweep.",
                "Every action, a gesture away", rise=False)


def s_details(c, t, d):
    phone_scene(c, t, ph(f"{WS}/details.webp"), "Liner notes for every song",
                "Singer, lyricist, composer, label", rise=False)


def s_night(c, t, d):
    img = ph(f"{WS}/player-dark.webp") if t < 1.6 else ph(f"{WS}/buds.webp")
    phone_scene(c, t, img, "Golden by night",
                "And it knows your earbuds the moment they connect", dark=1.0,
                rise=False)


def s_end(c, t, d):
    a = ease(t / 0.8)
    logo(c, W / 2, 700, 240, a, spin=-t * 10)
    text_center(c, "Noor", 850, font(SCRIPT, 200), GOLD, ease((t - 0.3) / 0.8),
                (1 - ease((t - 0.3) / 0.8)) * 30)
    rule(c, 1120, GOLD, ease((t - 0.7) / 0.6))
    text_center(c, "MUSIC IN A WARM LIGHT", 1160, font(SANS_M, 34), GOLD,
                ease((t - 0.9) / 0.6), 0, tracking=7)
    text_center(c, "Free on Android and Windows", 1330, font(SERIF, 58),
                (236, 220, 190), ease((t - 1.4) / 0.7), (1 - ease((t - 1.4) / 0.7)) * 20)


SCENES = [
    (0.0, 3.2, s_intro, 0.0),
    (3.2, 7.4, s_home, 0.0),
    (7.4, 11.0, s_slider, 0.0),
    (11.0, 15.4, s_swap, 0.0),
    (15.4, 19.4, s_actions, 0.0),
    (19.4, 22.6, s_details, 0.0),
    (22.6, 26.2, s_night, 1.0),
    (26.2, 30.0, s_end, 1.0),
]
XF = 0.45  # cross-fade


def draw_scene(i, t):
    s0, s1, fn, dark = SCENES[i]
    c = background(dark).convert("RGBA")
    fn(c, t - s0, dark)
    return c


def frame(n):
    t = n / FPS
    i = max(k for k, s in enumerate(SCENES) if s[0] <= t)
    s0 = SCENES[i][0]
    img = draw_scene(i, t)
    if i > 0 and t - s0 < XF:
        prev = draw_scene(i - 1, t)
        img = Image.blend(prev, img, ease_io((t - s0) / XF))
    # Fade from / to black at the very ends.
    if t < 0.35:
        img = Image.blend(Image.new("RGBA", img.size, (0, 0, 0, 255)), img, t / 0.35)
    if t > DUR - 0.6:
        img = Image.blend(img, Image.new("RGBA", img.size, (0, 0, 0, 255)),
                          (t - (DUR - 0.6)) / 0.6)
    return img.convert("RGB")


# ── Music: an original warm pad with a soft arpeggio ──────────────────────
def music(path):
    sr = 44100
    n = int(sr * DUR)
    tt = np.arange(n) / sr
    out = np.zeros(n)

    def hz(m):
        return 440 * 2 ** ((m - 69) / 12)

    # Fmaj7 – C – Am7 – G, each 3.75 s (two passes = 30 s)
    chords = [[53, 57, 60, 64], [48, 55, 60, 64], [45, 52, 55, 60], [43, 50, 55, 59]]
    bar = 3.75
    for k in range(8):
        ch = chords[k % 4]
        a, b = int(k * bar * sr), int(min((k + 1) * bar + 0.8, DUR) * sr)
        seg = tt[a:b] - k * bar
        env = np.minimum(1, seg / 0.9) * np.exp(-np.maximum(0, seg - bar) * 3)
        for m in ch:
            f = hz(m)
            for det in (-0.12, 0.12):
                out[a:b] += 0.035 * env * np.sin(2 * np.pi * (f + det) * seg)
        # bass
        fb = hz(ch[0] - 12)
        out[a:b] += 0.07 * env * np.sin(2 * np.pi * fb * seg)
    # arpeggio: eighth notes at 128 bpm-ish over the chord, an octave up
    step = bar / 8
    for k in range(int(DUR / step)):
        t0 = k * step
        if t0 < 1.5:  # let the intro breathe
            continue
        ch = chords[int(t0 // bar) % 4]
        m = ch[[0, 1, 2, 3, 2, 1, 3, 2][k % 8]] + 12
        a = int(t0 * sr)
        L = int(1.2 * sr)
        b = min(a + L, n)
        seg = tt[a:b] - t0
        env = np.exp(-seg * 4.5) * np.minimum(1, seg / 0.004)
        f = hz(m)
        tone = np.sin(2 * np.pi * f * seg) + 0.25 * np.sin(4 * np.pi * f * seg)
        out[a:b] += 0.05 * env * tone
    # a gentle echo
    d = int(0.29 * sr)
    for _ in range(3):
        out[d:] += out[:-d] * 0.28
    # fades
    out *= np.minimum(1, tt / 1.2) * np.minimum(1, (DUR - tt) / 2.0)
    out /= np.max(np.abs(out)) * 1.15
    st = np.stack([out, np.roll(out, 300)], axis=1)
    pcm = (st * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


if __name__ == "__main__":
    only = os.environ.get("ONLY")
    music(os.path.join(OUT, "music.wav"))
    rng = [int(x) for x in only.split(",")] if only else range(N)
    for n in rng:
        frame(n).save(os.path.join(FR, f"f_{n:05d}.png"), compress_level=1)
        if n % 60 == 0:
            print(n, flush=True)
