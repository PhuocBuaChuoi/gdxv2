#!/usr/bin/env python3
"""Generate and verify Easy Anti-Cheat integrity catalog (EasyAntiCheat/Certificates/base.bin + runtime.conf)
using anticheat_integritytool.exe from EOS SDK v1.20.1.2.

Requires Epic Developer Portal Client Integrity keys:
  - packaging/eac/keys/base_private.key (or env EAC_PRIVATE_KEY)
  - packaging/eac/keys/base_public.cer  (or env EAC_PUBLIC_CERT)
"""
from __future__ import annotations
import argparse
import os
import subprocess
import sys
import tempfile
import zipfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_EOS_SDK_DIR = r"C:\Users\Doan Nhat Phuoc\Downloads\EOS-SDK-61032899-Release-v1.20.1.2"
PRODUCT_ID = "fa9ef3b2340e411cb99136cb2bb586a4"
CFG_PATH = os.path.join(REPO_ROOT, "packaging", "eac", "anticheat_integritytool.cfg")


def find_integrity_tool(eos_sdk_dir: str, extract_dir: str) -> str:
    tools_dir = os.path.join(eos_sdk_dir, "SDK", "Tools")
    if not os.path.isdir(tools_dir):
        return ""
    zips = sorted(f for f in os.listdir(tools_dir) if f.startswith("EOS_AntiCheatTools-win32-x64-") and f.endswith(".zip"))
    if not zips:
        return ""
    with zipfile.ZipFile(os.path.join(tools_dir, zips[-1])) as zf:
        zf.extract("devtools/anticheat_integritytool.exe", extract_dir)
    return os.path.join(extract_dir, "devtools", "anticheat_integritytool.exe")


def find_eac_keys() -> tuple[str, str]:
    key_p = os.environ.get("EAC_PRIVATE_KEY", "").strip()
    cert_p = os.environ.get("EAC_PUBLIC_CERT", "").strip()
    keys_dir = os.path.join(REPO_ROOT, "packaging", "eac", "keys")
    if not key_p:
        for cand in [f"{PRODUCT_ID}_private.key", "base_private.key"]:
            p = os.path.join(keys_dir, cand)
            if os.path.isfile(p):
                key_p = p
                break
    if not cert_p:
        for cand in [f"{PRODUCT_ID}_cert.cer", "base_public.cer", "base.cer"]:
            p = os.path.join(keys_dir, cand)
            if os.path.isfile(p):
                cert_p = p
                break
    return key_p, cert_p


def run_integrity_tool(target_game_dir: str, eos_sdk_dir: str = "") -> dict:
    sdk_dir = eos_sdk_dir or os.environ.get("EOS_SDK_DIR", DEFAULT_EOS_SDK_DIR)
    key_p, cert_p = find_eac_keys()
    if not key_p or not cert_p:
        return {
            "ok": False,
            "skipped": True,
            "reason": "epic_portal_keys_not_placed",
            "hint": f"Place Epic Portal keys at packaging/eac/keys/base_private.key & base_public.cer",
        }
    with tempfile.TemporaryDirectory(prefix="eac_itool_") as td:
        tool = find_integrity_tool(sdk_dir, td)
        if not tool or not os.path.isfile(tool):
            return {"ok": False, "skipped": True, "reason": "integritytool_not_found"}
        cmd = [
            tool,
            "-productid", PRODUCT_ID,
            "-inkey", key_p,
            "-incert", cert_p,
            "-target_game_dir", target_game_dir,
            CFG_PATH,
        ]
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
        if r.returncode != 0:
            return {"ok": False, "skipped": False, "rc": r.returncode, "stdout": r.stdout, "stderr": r.stderr}
        ver = subprocess.run([tool, "-productid", PRODUCT_ID, "verify", target_game_dir], capture_output=True, text=True, timeout=60)
        return {
            "ok": ver.returncode == 0,
            "skipped": False,
            "verify_rc": ver.returncode,
            "stdout": (r.stdout + "\n" + ver.stdout).strip(),
        }


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", required=True, help="Target staged/installed game directory")
    args = ap.parse_args()
    res = run_integrity_tool(os.path.abspath(args.dir))
    print(res)
    sys.exit(0 if (res.get("ok") or res.get("skipped")) else 1)
