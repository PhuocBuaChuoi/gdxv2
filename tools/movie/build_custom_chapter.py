"""Build the "custom level" chapter from the real editor + playtest recording.

Input:  artifacts/promo/custom_gauntlet_<stamp>.mp4  (MCP record_mark, 1280x720)
Output: artifacts/promo/gdxv2_custom_level.mp4        (H.264 + AAC, ~35s)

Structure:
  intro card -> level editor build (real time) -> 2-player playtest -> outro card
Cards and the small overlays are drawn with Pillow, so Vietnamese glyphs render.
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
CLIP_GLOB = "custom_gauntlet_2026-*.mp4"

W, H = 1280, 720
FPS = 30
BG_TOP = (7, 10, 20)
BG_BOTTOM = (16, 26, 46)
CYAN = (53, 224, 255)
ORANGE = (255, 138, 61)
WHITE = (240, 247, 255)
MUTED = (140, 168, 199)

# Cut points measured from the record_mark timestamps of the successful run.
EDITOR_IN, EDITOR_OUT = 0.6, 8.4
PLAY_IN, PLAY_OUT = 9.4, 31.2


def find_ffmpeg() -> str:
    env = os.environ.get("FFMPEG_PATH")
    if env and Path(env).exists():
        return env
    found = shutil.which("ffmpeg")
    if found:
        return found
    try:
        import imageio_ffmpeg  # type: ignore

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception as exc:  # pragma: no cover
        raise SystemExit(f"ffmpeg not found (set FFMPEG_PATH): {exc}")


def font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont:
    names = (
        ["segoeuib.ttf", "arialbd.ttf", "seguisb.ttf"]
        if bold
        else ["segoeui.ttf", "arial.ttf"]
    )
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
            fill=tuple(
                int(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)
            ),
        )
    grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid)
    for x in range(0, W, 48):
        gd.line([(x, 0), (x, H)], fill=(120, 180, 255, 12))
    for y in range(0, H, 48):
        gd.line([(0, y), (W, y)], fill=(120, 180, 255, 12))
    return Image.alpha_composite(img.convert("RGBA"), grid).convert("RGB")


def glow_bar(drawl: ImageDraw.ImageDraw, x: int, y: int, w: int, h: int, color) -> None:
    for i in range(10, 0, -1):
        a = int(10 + (10 - i) * 2)
        drawl.rectangle([x - i, y - i, x + w + i, y + h + i], outline=color + (a,))
    drawl.rectangle([x, y, x + w, y + h], fill=color + (255,))


def card_intro() -> Path:
    img = background().convert("RGBA")
    d = ImageDraw.Draw(img)
    d.text((90, 84), "TỰ TẠO MÀN", font=font(112), fill=WHITE)
    d.text((94, 236), "từ Level Editor đến playtest 2 người", font=font(46), fill=CYAN)
    d.text(
        (96, 318),
        "dựng terrain từng dải · đặt 36 object · validate · save · F5",
        font=font(28, False),
        fill=MUTED,
    )
    glow_bar(d, 96, 386, 440, 6, ORANGE)
    d.text((96, 448), "cùng một file .gdx.json — không dựng sẵn, không cắt ghép", font=font(25, False), fill=MUTED)
    d.text((96, 492), "P1  A / D / W      P2  ← → ↑", font=font(27, False), fill=MUTED)
    out = CARDS / "custom_intro.png"
    img.convert("RGB").save(out)
    return out


def card_outro() -> Path:
    img = background().convert("RGBA")
    d = ImageDraw.Draw(img)
    d.text((90, 150), "MÀN TỰ TẠO", font=font(86), fill=WHITE)
    d.text((94, 264), "HOÀN THÀNH", font=font(78), fill=CYAN)
    d.text((96, 382), "36 object · 4 chặng · 2 người · 0 lần chết", font=font(33, False), fill=MUTED)
    d.text((96, 432), "3 sao — thời gian 00:20.89", font=font(33, False), fill=MUTED)
    glow_bar(d, 96, 500, 420, 6, ORANGE)
    d.text((96, 560), "cảm ơn đã xem — gdxv2", font=font(30, False), fill=MUTED)
    out = CARDS / "custom_outro.png"
    img.convert("RGB").save(out)
    return out


def badge_png(name: str, title: str, hint: str) -> Path:
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    f = font(21)
    tw = d.textlength(title, font=f)
    x0, y0 = (W - tw - 64) // 2, 18
    d.rounded_rectangle([x0, y0, x0 + tw + 56, y0 + 42], radius=12, fill=(7, 10, 20, 205), outline=CYAN + (210,), width=2)
    d.text((x0 + 26, y0 + 9), title, font=f, fill=WHITE)
    if hint:
        fh = font(22, False)
        d.rectangle([0, H - 54, W, H], fill=(5, 8, 16, 190))
        d.text((32, H - 42), hint, font=fh, fill=MUTED)
    out = CARDS / f"{name}.png"
    img.save(out)
    return out


def run(args: list[str]) -> None:
    proc = subprocess.run(args, capture_output=True, text=True)
    if proc.returncode != 0:
        raise SystemExit(f"ffmpeg failed ({proc.returncode}):\n{' '.join(args)}\n{proc.stderr[-2500:]}")


def card_segment(ff: str, png: Path, seconds: float, out: Path) -> None:
    run(
        [
            ff, "-hide_banner", "-y",
            "-loop", "1", "-t", f"{seconds}", "-i", str(png),
            "-f", "lavfi", "-t", f"{seconds}", "-i", "anullsrc=r=48000:cl=stereo",
            "-vf", f"scale={W}:{H},fps={FPS},format=yuv420p,fade=t=in:st=0:d=0.35",
            "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-shortest",
            str(out),
        ]
    )


def clip_segment(
    ff: str, clip: Path, start: float, end: float, overlay: Path | None, out: Path
) -> None:
    dur = end - start
    args = [
        ff, "-hide_banner", "-y",
        "-ss", f"{start}", "-t", f"{dur}", "-i", str(clip),
    ]
    if overlay is not None:
        args += ["-loop", "1", "-i", str(overlay)]
        graph = "[0:v]scale=1280:720,fps=30,format=rgba[base];[base][1:v]overlay=0:0,format=yuv420p[v]"
        args += ["-filter_complex", graph, "-map", "[v]", "-map", "0:a"]
    else:
        args += ["-vf", "scale=1280:720,fps=30,format=yuv420p"]
    args += [
        "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-shortest",
        str(out),
    ]
    run(args)


def duration_of(ff: str, path: Path) -> float:
    proc = subprocess.run([ff, "-hide_banner", "-i", str(path)], capture_output=True, text=True)
    for line in proc.stderr.splitlines():
        if line.strip().startswith("Duration:"):
            hh, mm, ss = line.split("Duration:")[1].split(",")[0].strip().split(":")
            return int(hh) * 3600 + int(mm) * 60 + float(ss)
    return 0.0


def main() -> None:
    ff = find_ffmpeg()
    CARDS.mkdir(parents=True, exist_ok=True)
    clips = sorted(PROMO.glob(CLIP_GLOB), key=lambda p: p.stat().st_mtime, reverse=True)
    if not clips:
        raise SystemExit(f"missing clip: {PROMO / CLIP_GLOB}")
    clip = clips[0]
    print(f"clip: {clip.name}  {duration_of(ff, clip):.2f}s")

    editor_badge = badge_png(
        "badge_editor",
        "LEVEL EDITOR · DỰNG MÀN THẬT",
        "terrain từng dải → 36 object → validate → save → F5",
    )
    play_badge = badge_png(
        "badge_play",
        "PLAYTEST · 2 NGƯỜI · 0 LẦN CHẾT",
        "P1  A / D / W      P2  ← → ↑      input thật, không teleport",
    )

    segments: list[Path] = []

    intro = CARDS / "seg_custom_intro.mp4"
    card_segment(ff, card_intro(), 3.4, intro)
    segments.append(intro)

    editor = CARDS / "seg_custom_editor.mp4"
    clip_segment(ff, clip, EDITOR_IN, EDITOR_OUT, editor_badge, editor)
    segments.append(editor)

    play = CARDS / "seg_custom_play.mp4"
    clip_segment(ff, clip, PLAY_IN, PLAY_OUT, play_badge, play)
    segments.append(play)

    outro_png = card_outro()
    outro = CARDS / "seg_custom_outro.mp4"
    run(
        [
            ff, "-hide_banner", "-y",
            "-loop", "1", "-t", "4.0", "-i", str(outro_png),
            "-f", "lavfi", "-t", "4.0", "-i", "anullsrc=r=48000:cl=stereo",
            "-vf", f"scale={W}:{H},fps={FPS},format=yuv420p,fade=t=out:st=3.4:d=0.6",
            "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-shortest",
            str(outro),
        ]
    )
    segments.append(outro)

    listing = CARDS / "custom_concat.txt"
    listing.write_text("".join(f"file '{p.as_posix()}'\n" for p in segments), encoding="utf-8")

    final = PROMO / "gdxv2_custom_level.mp4"
    run(
        [
            ff, "-hide_banner", "-y", "-f", "concat", "-safe", "0",
            "-i", str(listing), "-c", "copy", "-movflags", "+faststart", str(final),
        ]
    )
    seconds = duration_of(ff, final)
    print(f"chapter: {final}  {seconds:.2f}s  {final.stat().st_size/1e6:.1f} MB")
    (PROMO / "custom_level_info.json").write_text(
        json.dumps(
            {
                "file": str(final.relative_to(ROOT)),
                "source": str(clip.relative_to(ROOT)),
                "seconds": seconds,
                "resolution": [W, H],
                "fps": FPS,
                "sections": {
                    "intro": 3.4,
                    "editor": round(EDITOR_OUT - EDITOR_IN, 2),
                    "playtest": round(PLAY_OUT - PLAY_IN, 2),
                    "outro": 4.0,
                },
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
