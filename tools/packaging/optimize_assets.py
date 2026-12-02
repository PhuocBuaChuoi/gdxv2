#!/usr/bin/env python3
"""Lossless PNG recompression & stale .godot/imported cleanup for gdxv2.

Rules:
- NEVER touches potential_Assets/ (read-only provenance boundary).
- Preserves exact width, height, color channels, and pixel RGBA values 100% losslessly
  while re-encoding IDAT chunks at maximum zlib level 9.
- Purges stale .godot/imported/*.ctex left over from gdignored dev folders (artifacts/, scratch/).
"""
from __future__ import annotations
import glob
import os
import struct
import zlib

PNG_SIG = b"\x89PNG\r\n\x1a\n"


def _make_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype)
    crc = zlib.crc32(data, crc) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)


def recompress_png_lossless(path: str) -> tuple[int, int]:
    raw = open(path, "rb").read()
    if not raw.startswith(PNG_SIG):
        return len(raw), len(raw)

    pos = 8
    chunks: list[tuple[bytes, bytes]] = []
    idat_parts: list[bytes] = []
    while pos + 8 <= len(raw):
        length = struct.unpack(">I", raw[pos : pos + 4])[0]
        ctype = raw[pos + 4 : pos + 8]
        cdata = raw[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IDAT":
            idat_parts.append(cdata)
        elif ctype in (b"tEXt", b"zTXt", b"iTXt", b"tIME", b"pHYs"):
            continue
        else:
            chunks.append((ctype, cdata))
        if ctype == b"IEND":
            break

    if not idat_parts:
        return len(raw), len(raw)

    try:
        uncompressed = zlib.decompress(b"".join(idat_parts))
    except Exception:
        return len(raw), len(raw)

    best_idat = b"".join(idat_parts)
    for strategy in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FILTERED, zlib.Z_RLE):
        comp = zlib.compressobj(level=9, method=zlib.DEFLATED, wbits=15, memLevel=9, strategy=strategy)
        cand = comp.compress(uncompressed) + comp.flush()
        if len(cand) < len(best_idat):
            best_idat = cand

    if zlib.decompress(best_idat) != uncompressed:
        return len(raw), len(raw)

    out = bytearray(PNG_SIG)
    inserted_idat = False
    for ctype, cdata in chunks:
        if ctype == b"IEND" and not inserted_idat:
            out.extend(_make_chunk(b"IDAT", best_idat))
            inserted_idat = True
        out.extend(_make_chunk(ctype, cdata))

    if len(out) < len(raw):
        with open(path, "wb") as f:
            f.write(out)
        return len(raw), len(out)
    return len(raw), len(raw)


def purge_stale_imported() -> tuple[int, int]:
    imp_dir = os.path.join(".godot", "imported")
    if not os.path.isdir(imp_dir):
        return 0, 0
    valid_dests: set[str] = set()
    for root, dirs, files in os.walk("."):
        dirs[:] = [
            d
            for d in dirs
            if d not in (".git", ".godot", "artifacts", "godot_engine", "scratch", "tools", ".godot-mcp", ".cloud-attachments", "packaging", "build", ".tmp")
        ]
        for fn in files:
            if fn.endswith(".import"):
                p = os.path.join(root, fn)
                try:
                    txt = open(p, encoding="utf-8", errors="ignore").read()
                    for line in txt.splitlines():
                        if ".godot/imported/" in line:
                            for part in line.split('"'):
                                if ".godot/imported/" in part:
                                    valid_dests.add(os.path.basename(part))
                except Exception:
                    pass
    removed_count = 0
    removed_bytes = 0
    for fn in os.listdir(imp_dir):
        if fn not in valid_dests:
            fp = os.path.join(imp_dir, fn)
            if os.path.isfile(fp):
                removed_bytes += os.path.getsize(fp)
                os.remove(fp)
                removed_count += 1
    return removed_count, removed_bytes


def main() -> None:
    targets = sorted(glob.glob("assets/sprites/**/*.png", recursive=True))
    if os.path.isfile("resources/neon_tiles_atlas.png"):
        targets.append("resources/neon_tiles_atlas.png")

    before_total = 0
    after_total = 0
    changed = 0
    for p in targets:
        b, a = recompress_png_lossless(p)
        before_total += b
        after_total += a
        if a < b:
            changed += 1

    rm_cnt, rm_bytes = purge_stale_imported()
    print(
        f"PNG lossless optimization: {changed}/{len(targets)} files smaller | "
        f"{before_total/1024:.1f} KB -> {after_total/1024:.1f} KB "
        f"(saved {(before_total - after_total)/1024:.1f} KB)"
    )
    print(f"Purged stale .godot/imported files: {rm_cnt} files ({rm_bytes/1024:.1f} KB freed)")


if __name__ == "__main__":
    main()
