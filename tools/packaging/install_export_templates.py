#!/usr/bin/env python3
"""Download ONLY Windows x86_64 export templates from Godot 4.7.2-stable .tpz via HTTP Range.

Saves ~1.21 GB of bandwidth compared to downloading the full 1.28 GB .tpz archive.
Installs into %APPDATA%/Godot/export_templates/4.7.2.stable/
"""
from __future__ import annotations
import os
import struct
import urllib.request
import zlib

TPZ_URL = "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz"
WANTED = {
    "templates/version.txt",
    "templates/windows_release_x86_64.exe",
    "templates/windows_release_x86_64_console.exe",
    "templates/windows_debug_x86_64.exe",
    "templates/windows_debug_x86_64_console.exe",
}


def fetch_range(url: str, start: int, end: int) -> bytes:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "gdxv2-template-fetcher",
            "Range": f"bytes={start}-{end}",
        },
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        return resp.read()


def main() -> None:
    appdata = os.environ.get("APPDATA", "")
    dest_dir = os.path.join(appdata, "Godot", "export_templates", "4.7.2.stable")
    os.makedirs(dest_dir, exist_ok=True)

    if all(os.path.isfile(os.path.join(dest_dir, os.path.basename(w))) and os.path.getsize(os.path.join(dest_dir, os.path.basename(w))) > 0 for w in WANTED):
        print(f"Templates already installed in {dest_dir}")
        return

    head_req = urllib.request.Request(TPZ_URL, method="HEAD", headers={"User-Agent": "gdxv2-template-fetcher"})
    with urllib.request.urlopen(head_req, timeout=30) as resp:
        total_size = int(resp.headers["Content-Length"])
        final_url = resp.url

    tail_len = min(131072, total_size)
    tail = fetch_range(final_url, total_size - tail_len, total_size - 1)
    eocd_pos = tail.rfind(b"PK\x05\x06")
    loc_pos = tail.rfind(b"PK\x06\x07", 0, eocd_pos)
    if loc_pos >= 0:
        _, _, z64_off, _ = struct.unpack_from("<4sIQI", tail, loc_pos)
        z64 = fetch_range(final_url, z64_off, total_size - 1)
        _, _, _, _, _, _, _, _, cd_size, cd_offset = struct.unpack_from("<4sQHHIIQQQQ", z64, 0)
    else:
        _, _, _, _, _, cd_size, cd_offset, _ = struct.unpack_from("<4sHHHHIIH", tail, eocd_pos)

    cd = fetch_range(final_url, cd_offset, cd_offset + cd_size - 1)
    pos = 0
    while pos < len(cd):
        if cd[pos : pos + 4] != b"PK\x01\x02":
            break
        (_, _, _, _, comp, _, _, crc_expect, csize, usize, fn_len, ex_len, cm_len, _, _, _, lhoff) = struct.unpack_from(
            "<4sHHHHHHIIIHHHHHII", cd, pos
        )
        fn = cd[pos + 46 : pos + 46 + fn_len].decode("utf-8", errors="replace")
        extra = cd[pos + 46 + fn_len : pos + 46 + fn_len + ex_len]
        if csize == 0xFFFFFFFF or usize == 0xFFFFFFFF or lhoff == 0xFFFFFFFF:
            ep = 0
            while ep + 4 <= len(extra):
                eid, elen = struct.unpack_from("<HH", extra, ep)
                if eid == 1:
                    ep_off = ep + 4
                    if usize == 0xFFFFFFFF:
                        usize = struct.unpack_from("<Q", extra, ep_off)[0]
                        ep_off += 8
                    if csize == 0xFFFFFFFF:
                        csize = struct.unpack_from("<Q", extra, ep_off)[0]
                        ep_off += 8
                    if lhoff == 0xFFFFFFFF:
                        lhoff = struct.unpack_from("<Q", extra, ep_off)[0]
                ep += 4 + elen
        pos += 46 + fn_len + ex_len + cm_len

        if fn not in WANTED:
            continue
        out_file = os.path.join(dest_dir, os.path.basename(fn))
        if os.path.isfile(out_file) and os.path.getsize(out_file) == usize:
            print(f"Already present: {out_file} ({usize} B)")
            continue

        print(f"Fetching {fn} ({csize/1048576:.2f} MB compressed)...")
        lh_hdr = fetch_range(final_url, lhoff, lhoff + 29)
        _, _, _, _, _, _, _, _, _, lfn_len, lex_len = struct.unpack_from("<4sHHHHHIIIHH", lh_hdr, 0)
        data_start = lhoff + 30 + lfn_len + lex_len
        comp_bytes = fetch_range(final_url, data_start, data_start + csize - 1)
        if comp == 0:
            raw_bytes = comp_bytes
        elif comp == 8:
            raw_bytes = zlib.decompress(comp_bytes, -15)
        else:
            raise RuntimeError(f"Unsupported compression method {comp} for {fn}")
        crc_actual = zlib.crc32(raw_bytes) & 0xFFFFFFFF
        if crc_actual != crc_expect or len(raw_bytes) != usize:
            raise RuntimeError(f"CRC/size mismatch on {fn}")
        with open(out_file, "wb") as f:
            f.write(raw_bytes)
        print(f"Installed {out_file} ({len(raw_bytes)/1048576:.2f} MB)")


if __name__ == "__main__":
    main()
