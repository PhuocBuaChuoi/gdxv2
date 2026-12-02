"""Build the gdxv2 promo video from the real-time gameplay clips.

Input:  artifacts/promo/level_01.mp4 ... level_06.mp4  (MCP record_mark clips)
Output: artifacts/promo/gdxv2_promo.mp4               (1280x720, H.264 + AAC)

Cards are drawn with Pillow (the Windows UI fonts have Vietnamese glyphs) and
turned into silent segments by ffmpeg, then everything is concatenated.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
PROMO = ROOT / "artifacts" / "promo"
CARDS = PROMO / "cards"

W, H = 1280, 720
FPS = 30
BG_TOP = (7, 10, 20)
BG_BOTTOM = (16, 26, 46)
CYAN = (53, 224, 255)
ORANGE = (255, 138, 61)
WHITE = (240, 247, 255)
MUTED = (140, 168, 199)

LEVELS = [
    (1, "Hai làn màu & bệ nâng", "hào Cyan–Cam · nút TOGGLE/HOLD · xếp chồng"),
    (2, "Tàu chở đồng đội", "hộp đẩy lên bàn nút · bay qua hố gai"),
    (3, "Đảo trọng lực", "trần nhà thành sàn · UFO & cổng đổi dạng"),
    (4, "Tia laser", "làn bay trên cao · né tia theo chu kỳ"),
    (5, "Hố gai & hộp nổi", "bàn nút hai cực · hộp cân bằng"),
    (6, "Hộp, tia trần & DASH", "nút đồng bộ hai tầng · đập tường"),
]


def find_ffmpeg() -> str:
    env = os.environ.get("FFMPEG_PATH")
    if env and Path(env).exists():
        return env
    found = shutil.which("ffmpeg")
    if found:
        return found
    try:
        sys.path.insert(0, str(Path(sys.executable).parents[1] / "Lib" / "site-packages"))
        import imageio_ffmpeg  # type: ignore

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception as exc:  # pragma: no cover
        raise SystemExit(f"ffmpeg not found (set FFMPEG_PATH): {exc}")


def font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont:
    names = ["segoeuib.ttf", "arialbd.ttf", "seguisb.ttf"] if bold else ["segoeui.ttf", "arial.ttf"]
    for name in names:
        path = Path("C:/Windows/Fonts") / name
        if path.exists():
            return ImageFont.truetype(str(path), size)
    return ImageFont.load_default()


def background() -> Image.Image:
    img = Image.new("RGB", (W, H), BG_TOP)
    draw = ImageDraw.Draw(img)
    for y in range(H):
        t = y / (H - 1)
        draw.line(
            [(0, y), (W, y)],
            fill=(
                int(BG_TOP[0] + (BG_BOTTOM[0] - BG_TOP[0]) * t),
                int(BG_TOP[1] + (BG_BOTTOM[1] - BG_TOP[1]) * t),
                int(BG_TOP[2] + (BG_BOTTOM[2] - BG_TOP[2]) * t),
            ),
        )
    # faint 48px grid, like the game's tiles
    grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid)
    for x in range(0, W, 48):
        gd.line([(x, 0), (x, H)], fill=(120, 180, 255, 12))
    for y in range(0, H, 48):
        gd.line([(0, y), (W, y)], fill=(120, 180, 255, 12))
    img = Image.alpha_composite(img.convert("RGBA"), grid).convert("RGB")
    return img


def draw_glow_bar(draw: ImageDraw.ImageDraw, x: int, y: int, w: int, h: int, color) -> None:
    for i in range(10, 0, -1):
        a = int(10 + (10 - i) * 2)
        draw.rectangle([x - i, y - i, x + w + i, y + h + i], outline=color + (a,))
    draw.rectangle([x, y, x + w, y + h], fill=color + (255,))


def card_intro() -> Path:
    img = background().convert("RGBA")
    d = ImageDraw.Draw(img)
    d.text((90, 92), "GDXV2", font=font(150), fill=WHITE)
    d.text((96, 250), "PHÁ CẢ 6 MÀN — CO-OP", font=font(58), fill=CYAN)
    d.text((96, 330), "gameplay thật · điều khiển thật · một lượt chơi liên tục",
           font=font(30, False), fill=MUTED)
    draw_glow_bar(d, 96, 400, 420, 6, ORANGE)
    d.text((96, 470), "P1  A / D / W   ·   P2  ← → ↑", font=font(28, False), fill=MUTED)
    d.text((96, 512), "2 người · phối hợp · 6 màn", font=font(28, False), fill=MUTED)
    out = CARDS / "intro.png"
    img.convert("RGB").save(out)
    return out


def card_level(n: int, title: str, tag: str) -> Path:
    img = background().convert("RGBA")
    d = ImageDraw.Draw(img)
    d.text((90, 80), "GDXV2 · CO-OP", font=font(30), fill=MUTED)
    d.text((W - 90 - d.textlength(f"{n}/6", font=font(30)), 80), f"{n}/6", font=font(30), fill=CYAN)
    d.text((90, 176), f"MÀN {n}", font=font(120), fill=WHITE)
    d.text((94, 330), title, font=font(52), fill=CYAN)
    d.text((94, 404), tag, font=font(30, False), fill=MUTED)
    draw_glow_bar(d, 94, 486, 360, 6, ORANGE)
    for i in range(6):
        x = 94 + i * 46
        if i < n:
            d.ellipse([x, 560, x + 26, 586], fill=CYAN + (255,))
        else:
            d.ellipse([x, 560, x + 26, 586], outline=CYAN + (140,), width=3)
    out = CARDS / f"level_{n:02d}.png"
    img.convert("RGB").save(out)
    return out


def card_outro() -> Path:
    img = background().convert("RGBA")
    d = ImageDraw.Draw(img)
    d.text((90, 200), "6/6 MÀN", font=font(120), fill=WHITE)
    d.text((94, 356), "HOÀN THÀNH", font=font(64), fill=CYAN)
    d.text((94, 452), "cảm ơn đã xem — gdxv2", font=font(34, False), fill=MUTED)
    draw_glow_bar(d, 94, 520, 420, 6, ORANGE)
    out = CARDS / "outro.png"
    img.convert("RGB").save(out)
    return out


def run(args: list[str]) -> None:
    proc = subprocess.run(args, capture_output=True, text=True)
    if proc.returncode != 0:
        raise SystemExit(f"ffmpeg failed ({proc.returncode}):\n{' '.join(args)}\n{proc.stderr[-2500:]}")


def card_segment(ff: str, png: Path, seconds: float, out: Path) -> None:
    run([
        ff, "-hide_banner", "-y",
        "-loop", "1", "-t", f"{seconds}", "-i", str(png),
        "-f", "lavfi", "-t", f"{seconds}", "-i", "anullsrc=r=48000:cl=stereo",
        "-vf", f"scale={W}:{H},fps={FPS},format=yuv420p",
        "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-shortest",
        str(out),
    ])


def clip_segment(ff: str, clip: Path, out: Path) -> None:
    run([
        ff, "-hide_banner", "-y", "-i", str(clip),
        "-vf", f"scale={W}:{H},fps={FPS},format=yuv420p",
        "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
        str(out),
    ])


def duration_of(ff: str, path: Path) -> float:
    proc = subprocess.run([ff, "-hide_banner", "-i", str(path)], capture_output=True, text=True)
    for line in proc.stderr.splitlines():
        line = line.strip()
        if line.startswith("Duration:"):
            hh, mm, ss = line.split("Duration:")[1].split(",")[0].strip().split(":")
            return int(hh) * 3600 + int(mm) * 60 + float(ss)
    return 0.0


def main() -> None:
    ff = find_ffmpeg()
    CARDS.mkdir(parents=True, exist_ok=True)
    segments: list[Path] = []

    segments.append(CARDS / "seg_intro.mp4")
    card_segment(ff, card_intro(), 3.6, segments[-1])

    for n, title, tag in LEVELS:
        clip = PROMO / f"level_{n:02d}.mp4"
        if not clip.exists():
            raise SystemExit(f"missing clip: {clip}")
        card = CARDS / f"seg_card_{n:02d}.mp4"
        card_segment(ff, card_level(n, title, tag), 2.0, card)
        body = CARDS / f"seg_level_{n:02d}.mp4"
        clip_segment(ff, clip, body)
        segments.extend([card, body])
        print(f"level {n}: {duration_of(ff, clip):.1f}s of gameplay")

    segments.append(CARDS / "seg_outro.mp4")
    card_segment(ff, card_outro(), 4.4, segments[-1])

    listing = CARDS / "concat.txt"
    listing.write_text("".join(f"file '{p.as_posix()}'\n" for p in segments), encoding="utf-8")

    final = PROMO / "gdxv2_promo.mp4"
    run([
        ff, "-hide_banner", "-y", "-f", "concat", "-safe", "0", "-i", str(listing),
        "-c", "copy", "-movflags", "+faststart", str(final),
    ])
    seconds = duration_of(ff, final)
    print(f"promo: {final}  {seconds/60:.2f} min  {final.stat().st_size/1e6:.1f} MB")
    (PROMO / "promo_info.json").write_text(
        json.dumps(
            {"file": str(final.relative_to(ROOT)), "seconds": seconds,
             "resolution": [W, H], "fps": FPS,
             "clips": [f"artifacts/promo/level_{n:02d}.mp4" for n, _, _ in LEVELS]},
            ensure_ascii=False, indent=2,
        ),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
