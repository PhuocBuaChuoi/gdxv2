#!/usr/bin/env python3
"""Generate crisp Easy Anti-Cheat shield/wordmark assets (eac_logo.png, eac_shield_icon.png)
and refresh packaging/eac/EasyAntiCheat/SplashScreen.png with the EAC logo."""
from __future__ import annotations
import os
from PIL import Image, ImageDraw, ImageFont

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SPRITES = os.path.join(REPO, "assets", "sprites")
EAC_DIR = os.path.join(REPO, "packaging", "eac", "EasyAntiCheat")


def load_font(sz: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for fp in [
        r"C:\Windows\Fonts\bahnschrift.ttf",
        r"C:\Windows\Fonts\segoeuib.ttf",
        r"C:\Windows\Fonts\arialbd.ttf",
    ]:
        if os.path.isfile(fp):
            return ImageFont.truetype(fp, sz)
    return ImageFont.load_default()


def draw_eac_shield(size: int = 128) -> Image.Image:
    """Draw a high-resolution crisp geometric Easy Anti-Cheat blue/cyan shield emblem."""
    # Draw at 2x supersampling for razor-sharp anti-aliased vector edges
    S = size * 2
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    cx = S // 2

    # Outer metallic/ice-blue shield silhouette
    outer = [
        (cx, int(S * 0.06)),
        (int(S * 0.88), int(S * 0.20)),
        (int(S * 0.84), int(S * 0.62)),
        (cx, int(S * 0.94)),
        (int(S * 0.16), int(S * 0.62)),
        (int(S * 0.12), int(S * 0.20)),
    ]
    d.polygon(outer, fill=(18, 92, 178, 255), outline=(110, 232, 255, 255))

    # Inner deep cyber-blue shield body
    inner = [
        (cx, int(S * 0.12)),
        (int(S * 0.82), int(S * 0.24)),
        (int(S * 0.78), int(S * 0.59)),
        (cx, int(S * 0.87)),
        (int(S * 0.22), int(S * 0.59)),
        (int(S * 0.18), int(S * 0.24)),
    ]
    d.polygon(inner, fill=(10, 42, 92, 255), outline=(42, 185, 255, 230))

    # Right half slightly darker for iconic EAC two-tone 3D shield split
    right_half = [
        (cx, int(S * 0.12)),
        (int(S * 0.82), int(S * 0.24)),
        (int(S * 0.78), int(S * 0.59)),
        (cx, int(S * 0.87)),
    ]
    d.polygon(right_half, fill=(7, 30, 68, 255))

    # Iconic bright white/cyan stylized "EAC" chevron/bear-claw checkmark core inside shield
    # Crisp geometric E-shield checkmark + twin cyan bars
    chk = [
        (int(S * 0.30), int(S * 0.50)),
        (int(S * 0.44), int(S * 0.65)),
        (int(S * 0.72), int(S * 0.34)),
        (int(S * 0.66), int(S * 0.28)),
        (int(S * 0.44), int(S * 0.53)),
        (int(S * 0.35), int(S * 0.44)),
    ]
    d.polygon(chk, fill=(235, 250, 255, 255))
    # Top accent energy bar
    d.polygon(
        [
            (int(S * 0.34), int(S * 0.32)),
            (int(S * 0.54), int(S * 0.28)),
            (int(S * 0.50), int(S * 0.36)),
            (int(S * 0.34), int(S * 0.38)),
        ],
        fill=(0, 228, 255, 255),
    )
    # Crisp shield border highlight
    d.line(outer + [outer[0]], fill=(120, 236, 255, 255), width=max(3, S // 42))

    return im.resize((size, size), Image.Resampling.LANCZOS)


def build_eac_assets() -> None:
    shield = draw_eac_shield(96)
    shield_path = os.path.join(SPRITES, "eac_shield_icon.png")
    shield.save(shield_path, optimize=True)

    # Wide horizontal EAC logo badge (300x76 RGBA) for Main Menu bottom-right & splash
    w, h = 300, 76
    badge = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(badge)
    sh_sm = draw_eac_shield(60)
    badge.alpha_composite(sh_sm, (6, 8))

    f_top = load_font(22)
    f_bot = load_font(13)
    d.text((76, 13), "EASY", font=f_top, fill=(235, 248, 255, 255))
    ew = d.textlength("EASY ", font=f_top)
    d.text((int(76 + ew), 13), "ANTI-CHEAT", font=f_top, fill=(65, 224, 255, 255))
    d.text((77, 43), "EPIC ONLINE SERVICES · PROTECTED", font=f_bot, fill=(148, 205, 230, 225))
    # Thin cyan underline
    d.rectangle([76, 39, 286, 40], fill=(45, 205, 255, 165))

    logo_path = os.path.join(SPRITES, "eac_logo.png")
    badge.save(logo_path, optimize=True)
    print(f"Saved {shield_path} & {logo_path}")

    # Refresh packaging/eac/EasyAntiCheat/SplashScreen.png with prominent EAC shield + logo
    splash_path = os.path.join(EAC_DIR, "SplashScreen.png")
    if os.path.isfile(splash_path):
        sp = Image.open(splash_path).convert("RGBA")
        # Add subtle dark footer bar and composite the crisp EAC logo at bottom-right
        foot = Image.new("RGBA", sp.size, (0, 0, 0, 0))
        fd = ImageDraw.Draw(foot)
        fd.rectangle([505, 368, 782, 430], fill=(6, 14, 28, 210), outline=(45, 205, 255, 160), width=1)
        sp.alpha_composite(foot)
        eac_sm = badge.resize((256, 65), Image.Resampling.LANCZOS)
        sp.alpha_composite(eac_sm, (515, 367))
        sp.convert("RGB").save(splash_path, optimize=True)
        print(f"Updated {splash_path} with EAC logo")


if __name__ == "__main__":
    build_eac_assets()
