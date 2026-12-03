#!/usr/bin/env python3
"""Release builder for Wandering Duo Windows installer (build/WanderingDuo_Setup_x64.exe)."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD_DIR = os.path.join(REPO_ROOT, "build")
STAGING_THIN = os.path.join(BUILD_DIR, "staging_thin")
STAGING_PACKS = os.path.join(BUILD_DIR, "staging_packs")
INSTALLER_OUT = os.path.join(BUILD_DIR, "WanderingDuo_Setup_x64.exe")
CERT_OUT = os.path.join(BUILD_DIR, "WanderingDuo_CodeSign.cer")
ISS_FILE = os.path.join(REPO_ROOT, "packaging", "gdxv2_installer.iss")
DEFAULT_EOS_SDK_DIR = r"C:\Users\Doan Nhat Phuoc\Downloads\EOS-SDK-61032899-Release-v1.20.1.2"

# 104-byte ZIP Central Directory + EOCD trailer for templates/windows_release_x86_64.exe (Godot 4.7.2-stable)
GODOT_472_ZIP_TRAILER_HEX = (
    "504b010214001400020008005d86115d2856e81e02294202004e8306240000000000000000000000000000000000"
    "74656d706c617465732f77696e646f77735f72656c656173655f7838365f36342e657865"
    "504b0506000000000100010052000000602942020000"
)

sys.path.insert(0, os.path.dirname(__file__))
import generate_eac_catalog  # noqa: E402
import sign_release  # noqa: E402
import vault_packer_v2  # noqa: E402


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


def find_eos_sdk_dir() -> str:
    for cand in [os.environ.get("EOS_SDK_DIR", ""), DEFAULT_EOS_SDK_DIR]:
        if cand and os.path.isdir(os.path.join(cand, "SDK")):
            return cand
    return ""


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


def stage_eos_and_eac(eos_sdk_dir: str, staging_dir: str) -> list[str]:
    """Stage EOS SDK v1.20.1.2 DLL + real EAC bootstrapper/setup/localization from EOS SDK."""
    staged_rel: list[str] = []
    eac_dst = os.path.join(staging_dir, "EasyAntiCheat")
    os.makedirs(eac_dst, exist_ok=True)

    # 1. Extract EAC dist files (start_protected_game.exe, EasyAntiCheat_EOS_Setup.exe, Licenses, Localization)
    if eos_sdk_dir:
        dll_src = os.path.join(eos_sdk_dir, "SDK", "Bin", "EOSSDK-Win64-Shipping.dll")
        if os.path.isfile(dll_src):
            shutil.copy2(dll_src, os.path.join(staging_dir, "EOSSDK-Win64-Shipping.dll"))
            staged_rel.append("EOSSDK-Win64-Shipping.dll")

        tools_dir = os.path.join(eos_sdk_dir, "SDK", "Tools")
        eac_zips = [f for f in os.listdir(tools_dir) if f.startswith("EOS_AntiCheatTools-win32-x64-") and f.endswith(".zip")] if os.path.isdir(tools_dir) else []
        if eac_zips:
            zp = os.path.join(tools_dir, sorted(eac_zips)[-1])
            with zipfile.ZipFile(zp) as zf:
                for info in zf.infolist():
                    if info.is_dir() or not info.filename.startswith("dist/"):
                        continue
                    rel = info.filename[len("dist/"):]
                    # Keep our custom Wandering Duo Settings.json & SplashScreen.png instead of template placeholders
                    if rel in ("EasyAntiCheat/Settings.json", "EasyAntiCheat/SplashScreen.png"):
                        continue
                    target = os.path.join(staging_dir, rel.replace("/", os.sep))
                    os.makedirs(os.path.dirname(target), exist_ok=True)
                    with zf.open(info) as src_f, open(target, "wb") as dst_f:
                        shutil.copyfileobj(src_f, dst_f)
                    if rel in ("start_protected_game.exe", "EasyAntiCheat/EasyAntiCheat_EOS_Setup.exe"):
                        staged_rel.append(rel)

    # 2. Overlay our Wandering Duo EAC Settings.json, SplashScreen.png & any Certificates/*.bin
    eac_src = os.path.join(REPO_ROOT, "packaging", "eac", "EasyAntiCheat")
    if os.path.isdir(eac_src):
        shutil.copytree(eac_src, eac_dst, dirs_exist_ok=True)
        staged_rel.append("EasyAntiCheat/Settings.json")
    return staged_rel


def strip_dev_plugins_for_export(project_godot_path: str) -> str:
    """Temporarily strip dev-only GodotMcpRuntime autoload & godot_mcp plugin from project.godot during release export."""
    original = open(project_godot_path, "r", encoding="utf-8").read()
    cleaned_lines: list[str] = []
    for line in original.splitlines(keepends=True):
        if line.strip().startswith("GodotMcpRuntime="):
            continue
        if '"res://addons/godot_mcp/plugin.cfg", ' in line:
            line = line.replace('"res://addons/godot_mcp/plugin.cfg", ', "")
        elif ', "res://addons/godot_mcp/plugin.cfg"' in line:
            line = line.replace(', "res://addons/godot_mcp/plugin.cfg"', "")
        elif '"res://addons/godot_mcp/plugin.cfg"' in line:
            line = line.replace('"res://addons/godot_mcp/plugin.cfg"', "")
        cleaned_lines.append(line)
    open(project_godot_path, "w", encoding="utf-8", newline="").write("".join(cleaned_lines))
    return original


def audit_release_security(staging_dir: str, pck_path: str, vpak_path: str) -> None:
    """Hard-fail build if dev plugins (GodotMcpRuntime) or plaintext EOS secrets leak into release artifacts."""
    errors: list[str] = []
    # 1. Verify no plaintext eos_credentials.cfg exists anywhere in staging
    for r, _, fns in os.walk(staging_dir):
        for fn in fns:
            if fn.lower() == "eos_credentials.cfg":
                errors.append(f"Plaintext eos_credentials.cfg found in staging: {os.path.join(r, fn)}")

    # 2. Extract actual secret values from local resources/eos_credentials.cfg (if present) to verify zero plaintext presence
    secret_needles: list[bytes] = []
    local_cfg = os.path.join(REPO_ROOT, "resources", "eos_credentials.cfg")
    if os.path.isfile(local_cfg):
        for ln in open(local_cfg, "r", encoding="utf-8").read().splitlines():
            for key_name in ("client_secret", "encryption_key"):
                if ln.strip().startswith(key_name):
                    parts = ln.split("=", 1)
                    if len(parts) == 2:
                        val = parts[1].strip().strip('"').strip("'")
                        if len(val) >= 12 and not val.startswith("YOUR_"):
                            secret_needles.append(val.encode("utf-8"))

    # 3. Scan WanderingDuo.pck for dev plugin leaks & plaintext secrets
    pck_data = open(pck_path, "rb").read()
    for forbidden in (b"GodotMcpRuntime", b"addons/godot_mcp", b"eos_credentials.cfg"):
        if forbidden in pck_data:
            errors.append(f"Forbidden token {forbidden!r} leaked into WanderingDuo.pck")
    for needle in secret_needles:
        if needle in pck_data:
            errors.append("Plaintext EOS secret leaked into WanderingDuo.pck")

    # 4. Scan game_assets.vpak to prove AES-256-CBC encrypted it completely (zero plaintext secret bytes)
    vpak_data = open(vpak_path, "rb").read()
    for needle in secret_needles:
        if needle in vpak_data:
            errors.append("Plaintext EOS secret found unencrypted in game_assets.vpak")
    if b"eos_credentials.cfg" in vpak_data:
        errors.append("Unencrypted index path 'eos_credentials.cfg' found in game_assets.vpak")

    if errors:
        raise RuntimeError("RELEASE SECURITY AUDIT FAILED:\n  - " + "\n  - ".join(errors))
    print(f"Security audit: PASS (0 dev plugin leaks, 0 plaintext EOS secrets in PCK/VPAK/staging)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep-staging", action="store_true")
    parser.add_argument("--no-sign", action="store_true")
    args = parser.parse_args()

    os.chdir(REPO_ROOT)
    godot = find_godot()
    iscc = find_iscc()
    eos_sdk_dir = find_eos_sdk_dir()

    print(f"[1/7] Export templates check ({godot})")
    subprocess.run([sys.executable, "tools/packaging/install_export_templates.py"], check=True)

    print("[2/7] Asset optimization")
    subprocess.run([sys.executable, "tools/packaging/optimize_assets.py"], check=True)

    if os.path.isdir(STAGING_THIN):
        shutil.rmtree(STAGING_THIN)
    if os.path.isdir(STAGING_PACKS):
        shutil.rmtree(STAGING_PACKS)
    os.makedirs(STAGING_THIN, exist_ok=True)
    os.makedirs(os.path.join(STAGING_PACKS, "bonus_levels"), exist_ok=True)
    os.makedirs(os.path.join(STAGING_PACKS, "extra_assets"), exist_ok=True)

    print("[3/7] Export WanderingDuo.pck (dev plugins stripped)")
    pck_out = os.path.join(STAGING_THIN, "WanderingDuo.pck")
    proj_file = os.path.join(REPO_ROOT, "project.godot")
    orig_proj = strip_dev_plugins_for_export(proj_file)
    try:
        exp = subprocess.run(
            [godot, "--headless", "--path", ".", "--export-pack", "Windows Desktop", "build/staging_thin/WanderingDuo.pck"],
            capture_output=True,
            text=True,
            timeout=240,
        )
    finally:
        open(proj_file, "w", encoding="utf-8", newline="").write(orig_proj)
    if exp.returncode != 0 or not os.path.isfile(pck_out):
        print("STDOUT:", exp.stdout)
        print("STDERR:", exp.stderr)
        raise RuntimeError(f"Godot --export-pack failed (rc={exp.returncode})")
    print(f"WanderingDuo.pck: {os.path.getsize(pck_out)/1024:.1f} KB")

    print("[4/7] Pack core game_assets.vpak + optional extra_assets.vpak & bonus_levels")
    vpak_out = os.path.join(STAGING_THIN, "game_assets.vpak")
    extra_vpak_out = os.path.join(STAGING_PACKS, "extra_assets", "extra_assets.vpak")
    v_summary = vault_packer_v2.pack_vault(vpak_out, extra_out_path=extra_vpak_out)
    print("VAULT_PACK_V2_RESULT=" + json.dumps(v_summary))

    # Stage optional sample bonus levels into build/staging_packs/bonus_levels/
    bonus_src_dir = os.path.join(REPO_ROOT, "levels", "custom")
    staged_bonus_cnt = 0
    if os.path.isdir(bonus_src_dir):
        for fn in sorted(os.listdir(bonus_src_dir)):
            if fn.startswith("sample_") and fn.endswith(".gdx.json"):
                shutil.copy2(os.path.join(bonus_src_dir, fn), os.path.join(STAGING_PACKS, "bonus_levels", fn))
                staged_bonus_cnt += 1
    print(f"Optional packs: {staged_bonus_cnt} bonus sample levels + extra_assets.vpak ({os.path.getsize(extra_vpak_out)/1024:.1f} KB)")

    print(f"[5/7] Stage EOS v1.20.1.2, EAC bootstrapper/setup & integrity manifest (no plaintext credentials)")
    protected_files = ["WanderingDuo.pck", "game_assets.vpak"]
    protected_files += stage_eos_and_eac(eos_sdk_dir, STAGING_THIN)

    audit_release_security(STAGING_THIN, pck_out, vpak_out)

    with open(os.path.join(STAGING_THIN, "Uninstall_WanderingDuo.bat"), "w", encoding="utf-8", newline="\r\n") as uf:
        uf.write('@echo off\nif exist "%~dp0unins000.exe" start "" "%~dp0unins000.exe"\n')

    # Temporarily place exact install-time runtime binaries so anticheat_integritytool hashes the complete final install tree
    temp_runtime_bins: list[str] = []
    tpl_exe = os.path.expandvars(r"%APPDATA%\Godot\export_templates\4.7.2.stable\windows_release_x86_64.exe")
    eosg_dir = os.path.join(REPO_ROOT, "addons", "epic-online-services-godot", "bin", "windows")
    for src_b, dst_name in [
        (tpl_exe, "WanderingDuo.exe"),
        (os.path.join(eosg_dir, "libeosg.windows.template_release.x86_64.dll"), "libeosg.windows.template_release.x86_64.dll"),
        (os.path.join(eosg_dir, "x64", "xaudio2_9redist.dll"), "xaudio2_9redist.dll"),
    ]:
        if os.path.isfile(src_b):
            dst_b = os.path.join(STAGING_THIN, dst_name)
            shutil.copy2(src_b, dst_b)
            temp_runtime_bins.append(dst_b)

    eac_cat = generate_eac_catalog.run_integrity_tool(STAGING_THIN, eos_sdk_dir)
    for tb in temp_runtime_bins:
        if os.path.isfile(tb):
            os.remove(tb)

    if eac_cat.get("ok"):
        print("EAC Catalog  : generated & verified EasyAntiCheat/Certificates/base.bin + runtime.conf")
        for cert_rel in ["EasyAntiCheat/Certificates/base.bin", "EasyAntiCheat/Certificates/base.cer", "EasyAntiCheat/Certificates/runtime.conf"]:
            if os.path.isfile(os.path.join(STAGING_THIN, cert_rel.replace("/", os.sep))):
                protected_files.append(cert_rel)
    elif eac_cat.get("skipped"):
        print(f"EAC Catalog  : skipped ({eac_cat.get('reason')}) — local HMAC integrity.sig + AntiCheatGuard active")
    else:
        raise RuntimeError(f"EAC integrity tool failed: {eac_cat}")

    manifest = sign_release.write_integrity_manifest(STAGING_THIN, protected_files)
    print(f"integrity.sig: signed {len(manifest['files'])} protected files (HMAC-SHA256)")

    trailer_path = os.path.join(BUILD_DIR, "runtime_trailer.bin")
    with open(trailer_path, "wb") as tf:
        tf.write(bytes.fromhex(GODOT_472_ZIP_TRAILER_HEX))

    raw_bytes, file_cnt = dir_size_bytes(STAGING_THIN)
    pack_bytes, pack_cnt = dir_size_bytes(STAGING_PACKS)
    raw_bytes += pack_bytes
    file_cnt += pack_cnt

    print(f"[6/7] Compile installer ({iscc})")
    if os.path.isfile(INSTALLER_OUT):
        os.remove(INSTALLER_OUT)
    is_res = subprocess.run([iscc, "/Q", ISS_FILE], capture_output=True, text=True, timeout=300)
    if is_res.returncode != 0 or not os.path.isfile(INSTALLER_OUT):
        print("ISCC STDOUT:", is_res.stdout)
        print("ISCC STDERR:", is_res.stderr)
        raise RuntimeError(f"Inno Setup compilation failed (rc={is_res.returncode})")

    if os.path.isfile(trailer_path):
        os.remove(trailer_path)
    if not args.keep_staging:
        shutil.rmtree(STAGING_THIN, ignore_errors=True)
        shutil.rmtree(STAGING_PACKS, ignore_errors=True)

    if not args.no_sign:
        print("[7/7] Authenticode SHA-256 code signing (signtool.exe)")
        sign_res = sign_release.sign_pe_file(INSTALLER_OUT, export_cer_path=CERT_OUT)
        print("SIGN_RESULT  :", json.dumps(sign_res))
        if sign_res.get("ok"):
            print("VERIFY_SIGN  :", json.dumps(sign_release.verify_pe_signature(INSTALLER_OUT)))

    final_sz = os.path.getsize(INSTALLER_OUT)
    print(
        f"Build output : {INSTALLER_OUT} ({final_sz/1048576:.2f} MB)\n"
        f"Staged files : {file_cnt} ({raw_bytes/1048576:.2f} MB raw -> {final_sz/1048576:.2f} MB compressed)\n"
        f"SHA-256      : {sha256_file(INSTALLER_OUT)}"
    )

    mp = r"C:\Program Files\Windows Defender\MpCmdRun.exe"
    if os.path.isfile(mp):
        scan = subprocess.run([mp, "-Scan", "-ScanType", "3", "-File", INSTALLER_OUT, "-DisableRemediation"], capture_output=True, text=True)
        print(f"Defender scan: rc={scan.returncode} | {scan.stdout.strip().splitlines()[-1] if scan.stdout.strip() else ''}")


if __name__ == "__main__":
    main()
