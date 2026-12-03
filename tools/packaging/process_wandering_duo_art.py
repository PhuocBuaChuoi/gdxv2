#!/usr/bin/env python3
"""Process generated Wandering Duo logo, Ship/UFO sprites, title wordmark, EAC splash, and GD deco tiles."""
from __future__ import annotations
import math
import os
from collections import deque
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ARTIFACTS = r"C:\Users\Doan Nhat Phuoc\.gemini\antigravity\brain\0210a8e3-f746-4227-9ace-17b934ea01e9"
LOGO_SRC = os.path.join(ARTIFACTS, "wandering_duo_logo_1796289681880.jpg")
SHIPS_UFOS_SRC = os.path.join(ARTIFACTS, "wandering_duo_ships_ufos_1796289686582.jpg")
SPRITES_DIR = os.path.join(REPO, "assets", "sprites")
EAC_DIR = os.path.join(REPO, "packaging", "eac", "EasyAntiCheat")


def flood_remove_dark_bg(img: Image.Image, tol: int = 34) -> Image.Image:
    """Flood-fill remove dark background starting from image edges, preserving dark interior outlines."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()
    # Sample average corner color
    corners = [px[0, 0], px[w - 1, 0], px[0, h - 1], px[w - 1, h - 1]]
    bg_r = sum(c[0] for c in corners) // 4
    bg_g = sum(c[1] for c in corners) // 4
    bg_b = sum(c[2] for c in corners) // 4

    visited = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        q.append((x, 0))
        q.append((x, h - 1))
    for y in range(h):
        q.append((0, y))
        q.append((w - 1, y))

    def is_bg(r: int, g: int, b: int) -> bool:
        return abs(r - bg_r) + abs(g - bg_g) + abs(b - bg_b) <= tol * 3 and max(r, g, b) <= max(bg_r, bg_g, bg_b) + tol

    while q:
        x, y = q.popleft()
        idx = y * w + x
        if visited[idx]:
            continue
        r, g, b, a = px[x, y]
        if is_bg(r, g, b):
            visited[idx] = 1
            px[x, y] = (0, 0, 0, 0)
            if x > 0:
                q.append((x - 1, y))
            if x + 1 < w:
                q.append((x + 1, y))
            if y > 0:
                q.append((x, y - 1))
            if y + 1 < h:
                q.append((x, y + 1))

    # Soft fringe cleanup on pixels adjacent to transparent background
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if max(r, g, b) < 28:
                if (
                    px[x - 1, y][3] == 0
                    or px[x + 1, y][3] == 0
                    or px[x, y - 1][3] == 0
                    or px[x, y + 1][3] == 0
                ):
                    px[x, y] = (0, 0, 0, 0)
    return rgba


def crop_tight(img: Image.Image, pad: int = 2) -> Image.Image:
    bbox = img.getbbox()
    if not bbox:
        return img
    x0 = max(0, bbox[0] - pad)
    y0 = max(0, bbox[1] - pad)
    x1 = min(img.width, bbox[2] + pad)
    y1 = min(img.height, bbox[3] + pad)
    return img.crop((x0, y0, x1, y1))


def fit_sprite(img: Image.Image, target_w: int, target_h: int) -> Image.Image:
    tight = crop_tight(img, pad=1)
    scale = min((target_w - 2) / max(1, tight.width), (target_h - 2) / max(1, tight.height))
    nw = max(1, int(round(tight.width * scale)))
    nh = max(1, int(round(tight.height * scale)))
    resized = tight.resize((nw, nh), Image.Resampling.LANCZOS)
    # Crisp alpha threshold for pixel-art sharpness
    px = resized.load()
    for y in range(nh):
        for x in range(nw):
            r, g, b, a = px[x, y]
            if a < 70:
                px[x, y] = (0, 0, 0, 0)
            elif a < 210:
                px[x, y] = (r, g, b, min(255, int(a * 1.15)))
    canvas = Image.new("RGBA", (target_w, target_h), (0, 0, 0, 0))
    canvas.paste(resized, ((target_w - nw) // 2, (target_h - nh) // 2), resized)
    return canvas


def build_logo_and_splash() -> None:
    src = Image.open(LOGO_SRC).convert("RGBA")
    # Remove outer dark navy background cleanly around the hexagonal emblem
    clean = flood_remove_dark_bg(src, tol=30)
    tight = crop_tight(clean, pad=10)

    # Square 256x256 app_icon.png
    icon256 = fit_sprite(tight, 256, 256)
    icon_png = os.path.join(SPRITES_DIR, "app_icon.png")
    icon256.save(icon_png, optimize=True)

    # Multi-resolution Windows ICO
    icon_ico = os.path.join(SPRITES_DIR, "app_icon.ico")
    icon256.save(
        icon_ico,
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    print(f"Saved {icon_png} & {icon_ico}")

    # EAC SplashScreen.png (800x450)
    os.makedirs(EAC_DIR, exist_ok=True)
    splash = Image.new("RGBA", (800, 450), (8, 13, 26, 255))
    sd = ImageDraw.Draw(splash)
    # Subtle cyber grid lines (composited with real alpha)
    grid_overlay = Image.new("RGBA", (800, 450), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid_overlay)
    for gx in range(0, 800, 40):
        gd.line([(gx, 0), (gx, 450)], fill=(0, 210, 255, 22), width=1)
    for gy in range(0, 450, 40):
        gd.line([(0, gy), (800, gy)], fill=(0, 210, 255, 22), width=1)
    splash.alpha_composite(grid_overlay)
    # Outer neon cyber frame
    sd = ImageDraw.Draw(splash)
    sd.rectangle([10, 10, 789, 439], outline=(0, 225, 255, 180), width=2)
    sd.rectangle([16, 16, 783, 433], outline=(255, 165, 30, 90), width=1)

    emblem = fit_sprite(tight, 186, 186)
    splash.alpha_composite(emblem, (307, 30))

    # Load crisp system bold font for splash text
    def load_font(sz: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
        for fp in [
            r"C:\Windows\Fonts\bahnschrift.ttf",
            r"C:\Windows\Fonts\segoeuib.ttf",
            r"C:\Windows\Fonts\arialbd.ttf",
        ]:
            if os.path.isfile(fp):
                return ImageFont.truetype(fp, sz)
        return ImageFont.load_default()

    f_title = load_font(46)
    f_sub = load_font(17)
    # Draw "WANDERING" (cyan) + " DUO" (orange) centered
    w1 = sd.textlength("WANDERING ", font=f_title)
    w2 = sd.textlength("DUO", font=f_title)
    tx = int((800 - (w1 + w2)) / 2)
    ty = 232
    sd.text((tx + 2, ty + 2), "WANDERING ", font=f_title, fill=(0, 40, 60, 220))
    sd.text((tx, ty), "WANDERING ", font=f_title, fill=(45, 240, 255, 255))
    sd.text((int(tx + w1) + 2, ty + 2), "DUO", font=f_title, fill=(70, 35, 0, 220))
    sd.text((int(tx + w1), ty), "DUO", font=f_title, fill=(255, 178, 42, 255))

    sub_txt = "NEON CO-OP PLATFORMER  ·  EOS SDK v1.20"
    sw = sd.textlength(sub_txt, font=f_sub)
    sd.text((int((800 - sw) / 2), 296), sub_txt, font=f_sub, fill=(145, 200, 225, 220))
    # Centered gradient bar cleanly above footer
    for x in range(180, 620):
        t = (x - 180) / 440.0
        r = int(0 * (1 - t) + 255 * t)
        g = int(230 * (1 - t) + 160 * t)
        b = int(255 * (1 - t) + 20 * t)
        sd.line([(x, 330), (x, 334)], fill=(r, g, b, 230))

    splash_path = os.path.join(EAC_DIR, "SplashScreen.png")
    splash.convert("RGB").save(splash_path, optimize=True)
    print(f"Saved {splash_path}")


def build_title_wordmark() -> None:
    """Create crisp transparent cyber wordmark 'WANDERING DUO' for MainMenu TitleLogo."""
    w, h = 560, 168
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    def load_font(sz: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
        for fp in [
            r"C:\Windows\Fonts\bahnschrift.ttf",
            r"C:\Windows\Fonts\impact.ttf",
            r"C:\Windows\Fonts\segoeuib.ttf",
            r"C:\Windows\Fonts\arialbd.ttf",
        ]:
            if os.path.isfile(fp):
                return ImageFont.truetype(fp, sz)
        return ImageFont.load_default()

    f_main = load_font(62)
    f_tag = load_font(17)

    gd = ImageDraw.Draw(glow)
    w1 = gd.textlength("WANDERING ", font=f_main)
    w2 = gd.textlength("DUO", font=f_main)
    tx = int((w - (w1 + w2)) / 2)
    ty = 34

    # Neon glow layer
    gd.text((tx, ty), "WANDERING ", font=f_main, fill=(0, 235, 255, 210))
    gd.text((int(tx + w1), ty), "DUO", font=f_main, fill=(255, 160, 15, 210))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=7))
    canvas.alpha_composite(glow)

    d = ImageDraw.Draw(canvas)
    # Thick dark cyber outline for readability on any background
    for ox in range(-3, 4):
        for oy in range(-3, 4):
            if ox * ox + oy * oy <= 10:
                d.text((tx + ox, ty + oy), "WANDERING ", font=f_main, fill=(6, 16, 30, 240))
                d.text((int(tx + w1) + ox, ty + oy), "DUO", font=f_main, fill=(28, 14, 4, 240))

    # Crisp main fill + upper highlight bevel
    d.text((tx, ty + 2), "WANDERING ", font=f_main, fill=(0, 165, 215, 255))
    d.text((tx, ty), "WANDERING ", font=f_main, fill=(85, 246, 255, 255))
    d.text((int(tx + w1), ty + 2), "DUO", font=f_main, fill=(210, 110, 0, 255))
    d.text((int(tx + w1), ty), "DUO", font=f_main, fill=(255, 198, 64, 255))

    # Accent underline bar with cyan -> gold gradient
    bar_y = 114
    for x in range(44, w - 44):
        t = (x - 44) / float(w - 88)
        r = int(15 * (1 - t) + 255 * t)
        g = int(238 * (1 - t) + 175 * t)
        b = int(255 * (1 - t) + 36 * t)
        d.rectangle([x, bar_y, x, bar_y + 3], fill=(r, g, b, 245))

    sub = "NEON CO-OP PLATFORMER"
    sw = d.textlength(sub, font=f_tag)
    sx = int((w - sw) / 2)
    d.text((sx + 1, 127), sub, font=f_tag, fill=(4, 10, 20, 230))
    d.text((sx, 126), sub, font=f_tag, fill=(190, 238, 255, 235))

    out1 = os.path.join(SPRITES_DIR, "ui_logo_wandering_duo.png")
    out2 = os.path.join(SPRITES_DIR, "ui_logo_gdxv2.png")
    canvas.save(out1, optimize=True)
    canvas.save(out2, optimize=True)
    print(f"Saved {out1} & {out2}")


def build_ships_and_ufos() -> None:
    src = Image.open(SHIPS_UFOS_SRC).convert("RGBA")
    hw, hh = src.width // 2, src.height // 2
    quads = {
        "player_ship.png": (src.crop((0, 0, hw, hh)), 72, 44),
        "player_ship_p2.png": (src.crop((hw, 0, src.width, hh)), 72, 44),
        "player_ufo.png": (src.crop((0, hh, hw, src.height)), 64, 44),
        "player_ufo_p2.png": (src.crop((hw, hh, src.width, src.height)), 64, 44),
    }
    for fname, (crop_im, tw, th) in quads.items():
        clean = flood_remove_dark_bg(crop_im, tol=28)
        final_im = fit_sprite(clean, tw, th)
        out_p = os.path.join(SPRITES_DIR, fname)
        final_im.save(out_p, optimize=True)
        print(f"Saved {out_p} ({tw}x{th})")

    # Also build distinct alternate cyber variants (emerald/violet) for unlockable skins!
    def hue_variant(in_name: str, out_name: str, target_rgb: tuple[int, int, int]) -> None:
        im = Image.open(os.path.join(SPRITES_DIR, in_name)).convert("RGBA")
        px = im.load()
        tr, tg, tb = target_rgb
        for y in range(im.height):
            for x in range(im.width):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                mx = max(r, g, b)
                mn = min(r, g, b)
                sat = (mx - mn) / max(1.0, float(mx))
                if sat > 0.32 and mx > 70:
                    luma = mx / 255.0
                    nr = int(min(255, tr * luma + (255 - tr) * max(0.0, luma - 0.78) * 2.2))
                    ng = int(min(255, tg * luma + (255 - tg) * max(0.0, luma - 0.78) * 2.2))
                    nb = int(min(255, tb * luma + (255 - tb) * max(0.0, luma - 0.78) * 2.2))
                    px[x, y] = (nr, ng, nb, a)
        im.save(os.path.join(SPRITES_DIR, out_name), optimize=True)

    hue_variant("player_ship.png", "player_ship_alt.png", (190, 80, 255))
    hue_variant("player_ship_p2.png", "player_ship_p2_alt.png", (65, 255, 155))
    hue_variant("player_ufo.png", "player_ufo_alt.png", (190, 80, 255))
    hue_variant("player_ufo_p2.png", "player_ufo_p2_alt.png", (65, 255, 155))
    print("Saved alternate Ship/UFO skin variants")


def build_gd_deco_blocks() -> None:
    """Slice 6 crisp 48x48 Geometry Dash-inspired pixel-art decorative blocks from generated 3x2 sheet."""
    sheet_path = os.path.join(ARTIFACTS, "gd_deco_blocks_sheet_1796289982055.jpg")
    src = Image.open(sheet_path).convert("RGBA")
    cw, ch = src.width // 3, src.height // 2
    cells = [
        ("gd_deco_grid.png", 0, 0),
        ("gd_deco_chevron.png", 1, 0),
        ("gd_deco_diamond.png", 2, 0),
        ("gd_deco_pillar.png", 0, 1),
        ("gd_deco_frame.png", 1, 1),
        ("gd_deco_gear.png", 2, 1),
    ]
    for fname, gx, gy in cells:
        crop = src.crop((gx * cw, gy * ch, (gx + 1) * cw, (gy + 1) * ch))
        clean = flood_remove_dark_bg(crop, tol=22)
        if fname == "gd_deco_frame.png":
            # Also make inner hollow black center transparent for the Hologram Corner Frame
            px = clean.load()
            w, h = clean.size
            cx0, cy0, cx1, cy1 = int(w * 0.25), int(h * 0.25), int(w * 0.75), int(h * 0.75)
            for y in range(cy0, cy1):
                for x in range(cx0, cx1):
                    r, g, b, a = px[x, y]
                    if a > 0 and max(r, g, b) < 28:
                        px[x, y] = (0, 0, 0, 0)
        final_im = fit_sprite(clean, 48, 48)
        final_im.save(os.path.join(SPRITES_DIR, fname), optimize=True)

    # Color Trigger Editor Icon (GD-style prismatic COL badge)
    im = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([3, 3, 44, 44], fill=(16, 22, 38, 245), outline=(255, 255, 255, 230), width=2)
    d.pieslice([7, 7, 40, 40], 210, 330, fill=(255, 70, 110, 235))
    d.pieslice([7, 7, 40, 40], 330, 90, fill=(65, 240, 140, 235))
    d.pieslice([7, 7, 40, 40], 90, 210, fill=(0, 220, 255, 235))
    d.ellipse([14, 14, 33, 33], fill=(12, 18, 30, 255), outline=(255, 255, 255, 230), width=1)
    d.text((21, 18), "C", fill=(255, 255, 255, 255))
    im.save(os.path.join(SPRITES_DIR, "color_trigger_icon.png"), optimize=True)
    print("Saved 6 AI pixel-art GD deco blocks + color_trigger_icon.png")


if __name__ == "__main__":
    build_logo_and_splash()
    build_title_wordmark()
    build_ships_and_ufos()
    build_gd_deco_blocks()
