"""Compose App Store marketing screenshots: warm background + caption + rounded screenshot.
Usage: python compose.py <raw_dir> <out_dir>"""
import os, sys, glob
from PIL import Image, ImageDraw, ImageFont, ImageFilter

RAW, OUT = sys.argv[1], sys.argv[2]
SIZES = {"iPhone16ProMax": (1320, 2868), "iPadPro13inchM4": (2064, 2752)}
ORDER = ["7_home", "1_playlist", "2_song", "3_space", "4_invite", "5_apps", "0_welcome"]
CAP = {
    "en-US": {
        "7_home": ("Made together.", "See what they added, and why."),
        "1_playlist": ("One playlist.", "Every music app."),
        "3_space": ("A space for us.", "As many playlists as you like."),
        "2_song": ("Like the songs", "they picked for you."),
        "4_invite": ("Invite with", "one link."),
        "5_apps": ("Keep your app.", "Apple Music, YouTube Music, Spotify."),
        "0_welcome": ("Made for", "the two of you."),
    },
    "ko": {
        "7_home": ("함께 만드는 플리,", "무슨 노래를, 왜 골랐는지까지."),
        "1_playlist": ("플리는 하나로,", "음악 앱은 각자."),
        "3_space": ("우리만의 공간에", "플리를 원하는 만큼."),
        "2_song": ("골라준 노래에", "좋아요 한 번."),
        "4_invite": ("링크 하나로", "바로 초대."),
        "5_apps": ("쓰던 앱 그대로.", "애플뮤직 · 유튜브뮤직 · 스포티파이"),
        "0_welcome": ("둘을 위해", "만들었어요."),
    },
}
FONT_EN = r"C:\Windows\Fonts\segoeuib.ttf"
FONT_KO = r"C:\Windows\Fonts\malgunbd.ttf"
TOP, BOT = (255, 241, 234), (255, 222, 210)
INK, SUB = (43, 36, 33), (150, 110, 95)


def gradient(w, h):
    g = Image.linear_gradient("L").resize((w, h))
    return Image.composite(Image.new("RGB", (w, h), BOT), Image.new("RGB", (w, h), TOP), g)


def compose(shot, size, lang, title, sub):
    W, H = size
    bg = gradient(W, H)
    d = ImageDraw.Draw(bg)
    font = FONT_KO if lang == "ko" else FONT_EN
    s = W / 1320
    ft = ImageFont.truetype(font, int(96 * s if W < 1500 else 110))
    fs = ImageFont.truetype(font, int(56 * s if W < 1500 else 64))
    y = int(H * 0.065)
    for line, f, col in ((title, ft, INK), (sub, fs, SUB)):
        tw = d.textlength(line, font=f)
        d.text(((W - tw) / 2, y), line, font=f, fill=col)
        y += int(f.size * 1.28)
    # screenshot card
    top = y + int(H * 0.035)
    avail_h = H - top - int(H * 0.04)
    im = Image.open(shot).convert("RGB")
    scale = min((W * 0.82) / im.width, avail_h / im.height)
    sw, sh = int(im.width * scale), int(im.height * scale)
    im = im.resize((sw, sh), Image.LANCZOS)
    r = int(sw * (0.11 if W < 1500 else 0.045))
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=r, fill=255)
    x0 = (W - sw) // 2
    shadow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x0, top + 30, x0 + sw, top + sh + 30], radius=r, fill=90)
    shadow = shadow.filter(ImageFilter.GaussianBlur(45))
    bg = Image.composite(Image.new("RGB", (W, H), (170, 90, 70)), bg, shadow)
    border = Image.new("RGB", (sw + 16, sh + 16), (255, 255, 255))
    bmask = Image.new("L", border.size, 0)
    ImageDraw.Draw(bmask).rounded_rectangle([0, 0, sw + 15, sh + 15], radius=r + 8, fill=255)
    bg.paste(border, (x0 - 8, top - 8), bmask)
    bg.paste(im, (x0, top), mask)
    return bg


for dev, size in SIZES.items():
    for lang, caps in CAP.items():
        od = os.path.join(OUT, lang, dev)
        os.makedirs(od, exist_ok=True)
        for i, key in enumerate(ORDER):
            src = os.path.join(RAW, "ko" if lang == "ko" else "en", dev, f"store_{key}.png")
            if not os.path.exists(src):
                print("missing", src); continue
            compose(src, size, lang, *caps[key]).save(os.path.join(od, f"{i + 1}_{key}.png"))
        print("done", lang, dev)
