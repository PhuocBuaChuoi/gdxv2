#!/usr/bin/env python3
"""Build in-game Easy Anti-Cheat logo assets using the authentic EAC Bear icon
extracted from Epic Games' official start_protected_game.exe (EOS SDK v1.20.1.2).
Does NOT stamp an extra EAC badge on packaging/eac/EasyAntiCheat/SplashScreen.png
because start_protected_game.exe renders its own native EAC splash overlay."""
from __future__ import annotations
import ctypes
from ctypes import wintypes
import io
import os
import tempfile
import zipfile
from PIL import Image, ImageDraw, ImageFont

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SPRITES = os.path.join(REPO, "assets", "sprites")
DEFAULT_EOS_SDK_DIR = r"C:\Users\Doan Nhat Phuoc\Downloads\EOS-SDK-61032899-Release-v1.20.1.2"


def load_font(sz: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for fp in [
        r"C:\Windows\Fonts\bahnschrift.ttf",
        r"C:\Windows\Fonts\segoeuib.ttf",
        r"C:\Windows\Fonts\arialbd.ttf",
    ]:
        if os.path.isfile(fp):
            return ImageFont.truetype(fp, sz)
    return ImageFont.load_default()


def extract_official_eac_bear(eos_sdk_dir: str = DEFAULT_EOS_SDK_DIR) -> Image.Image:
    """Extract the official 256x256 Easy Anti-Cheat Bear PNG directly from start_protected_game.exe."""
    tools_dir = os.path.join(eos_sdk_dir, "SDK", "Tools")
    zips = sorted(f for f in os.listdir(tools_dir) if f.startswith("EOS_AntiCheatTools-win32-x64-") and f.endswith(".zip"))
    if not zips:
        raise FileNotFoundError("EOS_AntiCheatTools zip not found")

    with tempfile.TemporaryDirectory(prefix="eac_bear_") as td:
        with zipfile.ZipFile(os.path.join(tools_dir, zips[-1])) as zf:
            exe_path = zf.extract("dist/start_protected_game.exe", td)

        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        k32.LoadLibraryExW.argtypes = [wintypes.LPCWSTR, wintypes.HANDLE, wintypes.DWORD]
        k32.LoadLibraryExW.restype = wintypes.HMODULE
        k32.FindResourceW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p]
        k32.FindResourceW.restype = wintypes.HRSRC
        k32.SizeofResource.argtypes = [wintypes.HMODULE, wintypes.HRSRC]
        k32.SizeofResource.restype = wintypes.DWORD
        k32.LoadResource.argtypes = [wintypes.HMODULE, wintypes.HRSRC]
        k32.LoadResource.restype = wintypes.HGLOBAL
        k32.LockResource.argtypes = [wintypes.HGLOBAL]
        k32.LockResource.restype = ctypes.c_void_p
        k32.FreeLibrary.argtypes = [wintypes.HMODULE]
        ENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p, wintypes.LPARAM)
        k32.EnumResourceNamesW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ENUMPROC, wintypes.LPARAM]
        k32.EnumResourceNamesW.restype = wintypes.BOOL

        hmod = k32.LoadLibraryExW(exe_path, None, 2)
        png_bytes = b""

        def cb(h, t, name, lp):
            nonlocal png_bytes
            hres = k32.FindResourceW(h, name, t)
            if hres:
                sz = k32.SizeofResource(h, hres)
                hglob = k32.LoadResource(h, hres)
                ptr = k32.LockResource(hglob)
                buf = ctypes.string_at(ptr, sz)
                if buf.startswith(b"\x89PNG"):
                    png_bytes = buf
                    return False
            return True

        k32.EnumResourceNamesW(hmod, 3, ENUMPROC(cb), 0)
        k32.FreeLibrary(hmod)
        if not png_bytes:
            raise RuntimeError("Failed to extract official EAC Bear PNG from start_protected_game.exe")
        return Image.open(io.BytesIO(png_bytes)).convert("RGBA")


def build_eac_assets() -> None:
    bear_256 = extract_official_eac_bear()

    # Crisp 96x96 standalone Bear icon
    bear_96 = bear_256.resize((96, 96), Image.Resampling.LANCZOS)
    icon_path = os.path.join(SPRITES, "eac_shield_icon.png")
    bear_96.save(icon_path, optimize=True)

    # Wide horizontal EAC Bear logo badge (300x76 RGBA) for Startup Splash & MainMenu bottom-right
    w, h = 300, 76
    badge = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(badge)
    bear_sm = bear_256.resize((60, 60), Image.Resampling.LANCZOS)
    badge.alpha_composite(bear_sm, (8, 8))

    f_top = load_font(22)
    f_bot = load_font(13)
    d.text((78, 13), "EASY", font=f_top, fill=(235, 248, 255, 255))
    ew = d.textlength("EASY ", font=f_top)
    d.text((int(78 + ew), 13), "ANTI-CHEAT", font=f_top, fill=(65, 224, 255, 255))
    d.rectangle([78, 39, 288, 40], fill=(45, 205, 255, 165))
    d.text((79, 43), "EPIC ONLINE SERVICES · PROTECTED", font=f_bot, fill=(148, 205, 230, 225))

    logo_path = os.path.join(SPRITES, "eac_logo.png")
    badge.save(logo_path, optimize=True)
    print(f"Saved official EAC Bear assets: {icon_path} & {logo_path}")


if __name__ == "__main__":
    build_eac_assets()
