#!/usr/bin/env python3
"""Code-signing (Windows Authenticode via signtool.exe) and HMAC-SHA256 release integrity manifest generator."""
from __future__ import annotations
import glob
import hashlib
import hmac
import json
import os
import shutil
import subprocess
import sys

CERT_SUBJECT = "CN=Wandering Duo Studio"
CERT_FRIENDLY = "Wandering Duo Code Signing"

# Must match EosEacManager.derive_integrity_key() byte-for-byte
SHARD_A = bytes([
    0x57, 0x41, 0x4E, 0x44, 0x45, 0x52, 0x49, 0x4E,
    0x47, 0x5F, 0x44, 0x55, 0x4F, 0x5F, 0x41, 0x43,
    0xA7, 0x3D, 0x91, 0x5C, 0xE2, 0x0B, 0x68, 0xF4,
    0x19, 0x8E, 0x4A, 0xD3, 0x76, 0xC0, 0x2F, 0xB5,
])


def derive_integrity_key(domain: str = "release_manifest") -> bytes:
    mixed = bytes(SHARD_A[i] ^ ((i * 37 + 0x6D) & 0xFF) for i in range(32))
    h = hashlib.sha256()
    h.update(mixed)
    h.update(f"wandering_duo::hmac::v1::{domain}".encode("utf-8"))
    return h.digest()


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(262144)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def write_integrity_manifest(base_dir: str, rel_files: list[str], out_path: str | None = None) -> dict:
    files_map: dict[str, str] = {}
    for rel in sorted(set(rel_files)):
        norm = rel.replace("\\", "/")
        abs_p = os.path.join(base_dir, norm)
        if os.path.isfile(abs_p):
            files_map[norm] = sha256_file(abs_p)
    canonical = "\n".join(f"{k}={files_map[k]}" for k in sorted(files_map.keys()))
    key = derive_integrity_key("release_manifest")
    sig_hex = hmac.new(key, canonical.encode("utf-8"), hashlib.sha256).hexdigest()
    doc = {
        "schema": "wandering_duo_integrity_v1",
        "files": files_map,
        "hmac_sha256": sig_hex,
    }
    target = out_path or os.path.join(base_dir, "integrity.sig")
    with open(target, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2, sort_keys=True)
    return doc


def find_signtool() -> str:
    env_p = os.environ.get("SIGNTOOL_BIN", "")
    if env_p and os.path.isfile(env_p):
        return env_p
    which_p = shutil.which("signtool.exe") or shutil.which("signtool")
    if which_p:
        return which_p
    cands = sorted(glob.glob(r"C:\Program Files (x86)\Windows Kits\10\bin\*\x64\signtool.exe"))
    return cands[-1] if cands else ""


def ensure_local_codesign_cert(export_cer_path: str | None = None) -> str:
    """Return thumbprint of existing or newly created local Code Signing certificate in CurrentUser\\My."""
    ps_script = (
        f"$cert = Get-ChildItem Cert:\\CurrentUser\\My -CodeSigningCert | "
        f"Where-Object {{ $_.Subject -eq '{CERT_SUBJECT}' -and $_.NotAfter -gt (Get-Date).AddDays(30) }} | "
        f"Sort-Object NotAfter -Descending | Select-Object -First 1; "
        f"if (-not $cert) {{ "
        f"$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject '{CERT_SUBJECT}' "
        f"-FriendlyName '{CERT_FRIENDLY}' -CertStoreLocation 'Cert:\\CurrentUser\\My' "
        f"-HashAlgorithm SHA256 -KeyLength 2048 -NotAfter (Get-Date).AddYears(3); "
        f"}}; "
        + (f"Export-Certificate -Cert $cert -FilePath '{export_cer_path}' -Force | Out-Null; " if export_cer_path else "")
        + "Write-Output $cert.Thumbprint"
    )
    r = subprocess.run(
        ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps_script],
        capture_output=True,
        text=True,
        timeout=60,
    )
    if r.returncode != 0:
        raise RuntimeError(f"Failed to provision local code-signing cert: {r.stderr.strip()}")
    return r.stdout.strip().splitlines()[-1].strip()


def sign_pe_file(pe_path: str, export_cer_path: str | None = None) -> dict:
    """Sign a Windows PE executable (.exe/.dll) with Authenticode SHA-256 via signtool.exe."""
    if not os.path.isfile(pe_path):
        return {"ok": False, "reason": "file_not_found", "path": pe_path}
    signtool = find_signtool()
    if not signtool:
        return {"ok": False, "reason": "signtool_not_found", "path": pe_path}

    pfx = os.environ.get("SIGN_PFX_PATH", "").strip()
    pfx_pw = os.environ.get("SIGN_PFX_PASSWORD", "").strip()
    tsa = os.environ.get("SIGN_TIMESTAMP_URL", "http://timestamp.digicert.com").strip()

    base_cmd = [signtool, "sign", "/fd", "SHA256", "/d", "Wandering Duo"]
    mode = "local_self_signed"
    if pfx and os.path.isfile(pfx):
        base_cmd += ["/f", pfx]
        if pfx_pw:
            base_cmd += ["/p", pfx_pw]
        mode = "pfx_certificate"
    else:
        thumb = ensure_local_codesign_cert(export_cer_path)
        base_cmd += ["/sha1", thumb]

    # Try with RFC 3161 timestamp first, fallback without timestamp if offline
    attempts = [base_cmd + ["/tr", tsa, "/td", "SHA256", pe_path], base_cmd + [pe_path]]
    last_err = ""
    for idx, cmd in enumerate(attempts):
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        if r.returncode == 0:
            return {
                "ok": True,
                "mode": mode,
                "timestamped": (idx == 0),
                "path": pe_path,
                "signtool": signtool,
            }
        last_err = (r.stdout + "\n" + r.stderr).strip()
    return {"ok": False, "reason": last_err, "path": pe_path}


def verify_pe_signature(pe_path: str) -> dict:
    ps = (
        f"$s = Get-AuthenticodeSignature '{pe_path}'; "
        f"[PSCustomObject]@{{ Status=$s.Status.ToString(); Subject=$s.SignerCertificate.Subject; "
        f"Thumbprint=$s.SignerCertificate.Thumbprint; Algorithm=$s.SignerCertificate.SignatureAlgorithm.FriendlyName }} | ConvertTo-Json -Compress"
    )
    r = subprocess.run(
        ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if r.returncode != 0 or not r.stdout.strip():
        return {"ok": False, "raw": r.stderr.strip()}
    try:
        info = json.loads(r.stdout.strip())
        info["ok"] = bool(info.get("Thumbprint"))
        return info
    except Exception:
        return {"ok": False, "raw": r.stdout.strip()}


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: sign_release.py <pe_file>")
        sys.exit(1)
    res = sign_pe_file(sys.argv[1])
    print("SIGN_RESULT:", json.dumps(res))
    if res.get("ok"):
        print("VERIFY_RESULT:", json.dumps(verify_pe_signature(sys.argv[1])))
