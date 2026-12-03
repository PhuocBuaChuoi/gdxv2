#!/usr/bin/env python3
"""High-compression AssetVault packer (GDXVPAK1 compatible):
- Compresses large background textures as WebP (quality 86, ~70% smaller) and sprites as lossless WebP/PNG (whichever is smaller).
- Compresses every entry with ZSTD Level 22 (standard ZSTD frame natively decoded by Godot FileAccess.COMPRESSION_ZSTD).
- Encrypts each entry independently with AES-256-CBC + Keyed-SHA256 integrity tag so Godot AssetVault
  mounts ONLY the tiny encrypted index at startup and decompresses assets strictly on-demand in RAM when entering game!
"""
from __future__ import annotations
import argparse
import hashlib
import io
import json
import os
import secrets
import struct
import sys
import zstandard as zstd
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MAGIC = b"GDXVPAK1"
FORMAT_VERSION = 1
HEADER_SIZE = 72
COMP_NONE = 0
COMP_ZSTD = 1


def derive_default_key(custom_hex: str = "") -> bytes:
    if len(custom_hex) == 64:
        return bytes.fromhex(custom_hex)
    env_hex = os.environ.get("GDXV2_VAULT_KEY_HEX", "").strip()
    if len(env_hex) == 64:
        return bytes.fromhex(env_hex)
    shard_a = bytes([
        0x47, 0x44, 0x58, 0x56, 0x32, 0x5F, 0x4E, 0x45,
        0x4F, 0x4E, 0x5F, 0x56, 0x41, 0x55, 0x4C, 0x54,
        0x9A, 0xC3, 0x51, 0x7E, 0x2B, 0x84, 0xD0, 0x19,
        0x6F, 0xE2, 0x3C, 0xA5, 0x71, 0x08, 0xB6, 0x4D,
    ])
    shard_b = bytes([
        0x13, 0x7A, 0x91, 0x0C, 0xE5, 0x28, 0x63, 0xB4,
        0xDF, 0x10, 0x8E, 0x37, 0x59, 0xFA, 0x42, 0xC1,
        0x25, 0x68, 0xAD, 0xF0, 0x9E, 0x31, 0x77, 0xBC,
        0x04, 0x5B, 0x82, 0xE9, 0x1D, 0xCF, 0x60, 0x93,
    ])
    mixed = bytes((shard_a[i] ^ shard_b[(i * 7 + 3) % 32]) ^ ((i * 29 + 0x5A) & 0xFF) for i in range(32))
    h = hashlib.sha256()
    h.update(mixed)
    h.update(b"gdxv2::aes256::per_resource_vault::v1")
    return h.digest()


def compute_tag(key: bytes, iv: bytes, ciphertext: bytes) -> bytes:
    h = hashlib.sha256()
    h.update(key)
    h.update(iv)
    h.update(ciphertext)
    return h.digest()


def pkcs7_pad(data: bytes) -> bytes:
    pad_len = 16 - (len(data) % 16)
    return data + bytes([pad_len] * pad_len)


def aes256_encrypt_cbc(plain: bytes, key: bytes, iv: bytes) -> bytes:
    cipher = Cipher(algorithms.AES(key), modes.CBC(iv))
    enc = cipher.encryptor()
    return enc.update(pkcs7_pad(plain)) + enc.finalize()


def optimize_entry_bytes(res_path: str, raw: bytes) -> bytes:
    """Use WebP (lossy q=86 for large bg_* textures, lossless for pixel-art sprites) if smaller than PNG."""
    low = res_path.lower()
    if not low.endswith(".png"):
        return raw
    fname = os.path.basename(low)
    try:
        im = Image.open(io.BytesIO(raw))
        buf = io.BytesIO()
        if fname.startswith("bg_") or fname.startswith("decor_"):
            im.convert("RGBA").save(buf, format="WEBP", quality=86, method=6)
        else:
            im.convert("RGBA").save(buf, format="WEBP", lossless=True, quality=100, method=6)
        webp_bytes = buf.getvalue()
        if 12 < len(webp_bytes) < len(raw):
            return webp_bytes
    except Exception:
        pass
    return raw


def collect_entries() -> dict[str, bytes]:
    entries: dict[str, bytes] = {}
    sprites_root = os.path.join(REPO_ROOT, "assets", "sprites")
    for r, _, fns in os.walk(sprites_root):
        for fn in sorted(fns):
            if fn.startswith(".") or not fn.lower().endswith(".png"):
                continue
            if fn.startswith("ai_") and fn not in ("ai_tile_cyber_block.png", "ai_cyber_arrow.png"):
                continue
            abs_p = os.path.join(r, fn)
            rel = os.path.relpath(abs_p, REPO_ROOT).replace("\\", "/")
            res_p = "res://" + rel
            entries[res_p] = open(abs_p, "rb").read()

    lang_root = os.path.join(REPO_ROOT, "resources", "lang")
    for fn in sorted(os.listdir(lang_root)):
        if fn.lower().endswith(".json"):
            abs_p = os.path.join(lang_root, fn)
            entries["res://resources/lang/" + fn] = open(abs_p, "rb").read()

    atlas_p = os.path.join(REPO_ROOT, "resources", "neon_tiles_atlas.png")
    if os.path.isfile(atlas_p):
        entries["res://resources/neon_tiles_atlas.png"] = open(atlas_p, "rb").read()

    # Mã hóa cấu hình EOS credentials trực tiếp bên trong vault AES-256-CBC (không để file thuần bên ngoài)
    eos_cfg_p = os.path.join(REPO_ROOT, "resources", "eos_credentials.cfg")
    if not os.path.isfile(eos_cfg_p):
        eos_cfg_p = os.path.join(REPO_ROOT, "resources", "eos_credentials.example.cfg")
    if os.path.isfile(eos_cfg_p):
        entries["res://resources/eos_credentials.cfg"] = open(eos_cfg_p, "rb").read()
    return entries


EXTRA_ASSET_PATHS: frozenset[str] = frozenset({
    "res://assets/sprites/player_ship_alt.png",
    "res://assets/sprites/player_ship_p2_alt.png",
    "res://assets/sprites/player_ufo_alt.png",
    "res://assets/sprites/player_ufo_p2_alt.png",
    "res://assets/sprites/ui/decor/decor_crimson_synth.png",
    "res://assets/sprites/ui/decor/decor_cyber_cyan.png",
    "res://assets/sprites/ui/decor/decor_emerald_matrix.png",
    "res://assets/sprites/ui/decor/decor_solar_gold.png",
})


def _pack_entries_to_file(out_path: str, raw_entries: dict[str, bytes]) -> dict:
    key = derive_default_key()
    cctx = zstd.ZstdCompressor(level=22)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    index_dict: dict[str, dict] = {}
    orig_total = 0
    opt_total = 0
    enc_total = 0

    with open(out_path, "wb") as f:
        f.write(b"\x00" * HEADER_SIZE)
        for res_path in sorted(raw_entries.keys()):
            orig = raw_entries[res_path]
            orig_total += len(orig)
            raw = optimize_entry_bytes(res_path, orig)
            opt_total += len(raw)

            comp_mode = COMP_NONE
            payload = raw
            if len(raw) >= 64:
                z = cctx.compress(raw)
                if 0 < len(z) < len(raw):
                    payload = z
                    comp_mode = COMP_ZSTD

            iv = secrets.token_bytes(16)
            enc = aes256_encrypt_cbc(payload, key, iv)
            tag = compute_tag(key, iv, enc)
            offset = f.tell()
            f.write(enc)
            enc_total += len(enc)
            index_dict[res_path] = {
                "o": offset,
                "c": len(enc),
                "r": len(raw),
                "u": len(payload),
                "m": comp_mode,
                "iv": iv.hex(),
                "tag": tag.hex(),
            }

        idx_json = json.dumps(index_dict, separators=(",", ":")).encode("utf-8")
        idx_zstd = cctx.compress(idx_json)
        idx_iv = secrets.token_bytes(16)
        idx_enc = aes256_encrypt_cbc(idx_zstd, key, idx_iv)
        idx_tag = compute_tag(key, idx_iv, idx_enc)
        idx_offset = f.tell()
        f.write(idx_enc)
        final_size = f.tell()

        f.seek(0)
        f.write(MAGIC)
        f.write(struct.pack("<IIQII", FORMAT_VERSION, len(index_dict), idx_offset, len(idx_enc), len(idx_json)))
        f.write(idx_iv[:16])
        f.write(idx_tag[:24])

    return {
        "ok": True,
        "entries": len(index_dict),
        "orig_bytes": orig_total,
        "optimized_bytes": opt_total,
        "encrypted_payload_bytes": enc_total,
        "vault_file_bytes": final_size,
        "compression_ratio_pct": round((1.0 - final_size / max(1, orig_total)) * 100.0, 1),
    }


def pack_vault(out_path: str, extra_out_path: str | None = None) -> dict:
    raw_entries = collect_entries()
    if extra_out_path:
        core_entries = {k: v for k, v in raw_entries.items() if k not in EXTRA_ASSET_PATHS}
        extra_entries = {k: v for k, v in raw_entries.items() if k in EXTRA_ASSET_PATHS}
        core_summary = _pack_entries_to_file(out_path, core_entries)
        extra_summary = _pack_entries_to_file(extra_out_path, extra_entries)
        core_summary["extra_pack"] = extra_summary
        return core_summary
    return _pack_entries_to_file(out_path, raw_entries)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="build/staging_thin/game_assets.vpak")
    ap.add_argument("--extra-out", default="")
    args = ap.parse_args()
    summary = pack_vault(args.out, args.extra_out or None)
    print("VAULT_PACK_V2_RESULT=" + json.dumps(summary))
