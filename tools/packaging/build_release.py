#!/usr/bin/env python3
"""Release builder for GDXv2 Windows installer (build/gdxv2_Setup_x64.exe)."""
from __future__ import annotations
import argparse
import hashlib
import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD_DIR = os.path.join(REPO_ROOT, "build")
STAGING_THIN = os.path.join(BUILD_DIR, "staging_thin")
INSTALLER_OUT = os.path.join(BUILD_DIR, "gdxv2_Setup_x64.exe")
ISS_FILE = os.path.join(REPO_ROOT, "packaging", "gdxv2_installer.iss")

# 104-byte ZIP Central Directory + EOCD trailer for templates/windows_release_x86_64.exe (Godot 4.7.2-stable)
GODOT_472_ZIP_TRAILER_HEX = (
    "504b010214001400020008005d86115d2856e81e02294202004e8306240000000000000000000000000000000000"
    "74656d706c617465732f77696e646f77735f72656c656173655f7838365f36342e657865"
    "504b0506000000000100010052000000602942020000"
)


def find_godot() -> str:
    for cand in [
        os.environ.get("GODOT_BIN", ""),
        os.path.expandvars(r"%LOCALAPPDATA%\Programs\Godot\godot.exe"),
        os.path.join(REPO_ROOT, "godot_engine", "Godot_v4.7.2-stable_win64.exe"),
        shutil.which("godot") or "",
    ]:
        if cand and os.path.isfile(cand):
            return cand
    raise FileNotFoundError("Godot 4.7.2 executable not found")


def find_iscc() -> str:
    for cand in [
        os.environ.get("ISCC_BIN", ""),
        os.path.expandvars(r"%LOCALAPPDATA%\Programs\Inno Setup 7\ISCC.exe"),
        os.path.expandvars(r"%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"),
        r"C:\Program Files (x86)\Inno Setup 7\ISCC.exe",
        r"C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        shutil.which("iscc") or "",
    ]:
        if cand and os.path.isfile(cand):
            return cand
    raise FileNotFoundError("Inno Setup compiler (ISCC.exe) not found")


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(512 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def dir_size_bytes(root: str) -> tuple[int, int]:
    total = 0
    cnt = 0
    for r, _, fns in os.walk(root):
        for fn in fns:
            total += os.path.getsize(os.path.join(r, fn))
            cnt += 1
    return total, cnt


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep-staging", action="store_true")
    args = parser.parse_args()

    os.chdir(REPO_ROOT)
    godot = find_godot()
    iscc = find_iscc()

    print(f"[1/6] Export templates check ({godot})")
    subprocess.run([sys.executable, "tools/packaging/install_export_templates.py"], check=True)

    print("[2/6] Asset optimization")
    subprocess.run([sys.executable, "tools/packaging/optimize_assets.py"], check=True)

    if os.path.isdir(STAGING_THIN):
        shutil.rmtree(STAGING_THIN)
    os.makedirs(STAGING_THIN, exist_ok=True)

    print("[3/6] Export gdxv2.pck")
    pck_out = os.path.join(STAGING_THIN, "gdxv2.pck")
    exp = subprocess.run(
        [godot, "--headless", "--path", ".", "--export-pack", "Windows Desktop", "build/staging_thin/gdxv2.pck"],
        capture_output=True,
        text=True,
        timeout=240,
    )
    if exp.returncode != 0 or not os.path.isfile(pck_out):
        print("STDOUT:", exp.stdout)
        print("STDERR:", exp.stderr)
        raise RuntimeError(f"Godot --export-pack failed (rc={exp.returncode})")
    print(f"gdxv2.pck: {os.path.getsize(pck_out)/1024:.1f} KB")

    print("[4/6] Pack game_assets.vpak")
    vp = subprocess.run(
        [godot, "--headless", "--path", ".", "--script", "tools/packaging/vault_packer.gd", "--", "--out=build/staging_thin/game_assets.vpak"],
        capture_output=True,
        text=True,
        timeout=120,
    )
    print(vp.stdout.strip())
    if vp.returncode != 0 or not os.path.isfile(os.path.join(STAGING_THIN, "game_assets.vpak")):
        print("STDERR:", vp.stderr)
        raise RuntimeError("Vault packing failed")

    print("[5/6] Stage EAC config, EOS config, and uninstaller shortcut")
    eac_src = os.path.join(REPO_ROOT, "packaging", "eac", "EasyAntiCheat")
    if os.path.isdir(eac_src):
        shutil.copytree(eac_src, os.path.join(STAGING_THIN, "EasyAntiCheat"), dirs_exist_ok=True)

    eos_cfg_src = os.path.join(REPO_ROOT, "resources", "eos_credentials.cfg")
    if not os.path.isfile(eos_cfg_src):
        eos_cfg_src = os.path.join(REPO_ROOT, "resources", "eos_credentials.example.cfg")
    shutil.copy2(eos_cfg_src, os.path.join(STAGING_THIN, "eos_credentials.cfg"))

    with open(os.path.join(STAGING_THIN, "Uninstall_GDXv2.bat"), "w", encoding="utf-8", newline="\r\n") as uf:
        uf.write('@echo off\nif exist "%~dp0unins000.exe" start "" "%~dp0unins000.exe"\n')

    trailer_path = os.path.join(BUILD_DIR, "runtime_trailer.bin")
    with open(trailer_path, "wb") as tf:
        tf.write(bytes.fromhex(GODOT_472_ZIP_TRAILER_HEX))

    raw_bytes, file_cnt = dir_size_bytes(STAGING_THIN)

    print(f"[6/6] Compile installer ({iscc})")
    if os.path.isfile(INSTALLER_OUT):
        os.remove(INSTALLER_OUT)
    is_res = subprocess.run([iscc, "/Q", ISS_FILE], capture_output=True, text=True, timeout=180)
    if is_res.returncode != 0 or not os.path.isfile(INSTALLER_OUT):
        print("ISCC STDOUT:", is_res.stdout)
        print("ISCC STDERR:", is_res.stderr)
        raise RuntimeError(f"Inno Setup compilation failed (rc={is_res.returncode})")

    if os.path.isfile(trailer_path):
        os.remove(trailer_path)
    if not args.keep_staging:
        shutil.rmtree(STAGING_THIN, ignore_errors=True)

    final_sz = os.path.getsize(INSTALLER_OUT)
    print(
        f"Build output : {INSTALLER_OUT} ({final_sz/1048576:.2f} MB)\n"
        f"Staged files : {file_cnt} ({raw_bytes/1048576:.2f} MB)\n"
        f"SHA-256      : {sha256_file(INSTALLER_OUT)}"
    )

    mp = r"C:\Program Files\Windows Defender\MpCmdRun.exe"
    if os.path.isfile(mp):
        scan = subprocess.run([mp, "-Scan", "-ScanType", "3", "-File", INSTALLER_OUT, "-DisableRemediation"], capture_output=True, text=True)
        print(f"Defender scan: rc={scan.returncode} | {scan.stdout.strip().splitlines()[-1] if scan.stdout.strip() else ''}")


if __name__ == "__main__":
    main()
