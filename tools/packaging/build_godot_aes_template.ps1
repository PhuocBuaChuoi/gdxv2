# Tùy chọn nâng cao: Biên dịch Custom Export Template Godot 4.7.2 tích hợp khóa SCRIPT_AES256_ENCRYPTION_KEY ở tầng C++ Engine.
# Yêu cầu: Python 3.10+, SCons (`pip install scons`), Visual Studio Build Tools (MSVC x64) hoặc MinGW-w64 LLVM.
param(
    [string]$GodotTag = "4.7.2-stable"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$SecretsDir = Join-Path $RepoRoot "packaging\secrets"
$TemplatesOut = Join-Path $RepoRoot "build\templates"
New-Item -ItemType Directory -Force -Path $SecretsDir, $TemplatesOut | Out-Null

$KeyFile = Join-Path $SecretsDir "godot_pck.aeskey"
if (-not (Test-Path $KeyFile)) {
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $hex = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
    Set-Content -Path $KeyFile -Value $hex -NoNewline
    Write-Host "[AES-256] Generated new 256-bit key in $KeyFile"
}
$env:SCRIPT_AES256_ENCRYPTION_KEY = (Get-Content -Path $KeyFile -Raw).Trim()

$SrcParent = Join-Path $RepoRoot ".tmp\godot_src"
$SrcArchive = Join-Path $SrcParent "godot-$GodotTag.tar.xz"
$SrcDir = Join-Path $SrcParent "godot-$GodotTag"
New-Item -ItemType Directory -Force -Path $SrcParent | Out-Null

if (-not (Test-Path $SrcDir)) {
    if (-not (Test-Path $SrcArchive)) {
        $url = "https://github.com/godotengine/godot/releases/download/$GodotTag/godot-$GodotTag.tar.xz"
        Write-Host "[Godot] Downloading source $url ..."
        Invoke-WebRequest -Uri $url -OutFile $SrcArchive
    }
    Write-Host "[Godot] Extracting source..."
    tar -xf $SrcArchive -C $SrcParent
}

Push-Location $SrcDir
try {
    scons platform=windows target=template_release arch=x86_64 optimize=size lto=full production=yes debug_symbols=no
    Copy-Item "bin\godot.windows.template_release.x86_64.exe" (Join-Path $TemplatesOut "windows_release_x86_64_aes256.exe") -Force
    Write-Host "[OK] Built custom AES-256 template: $TemplatesOut\windows_release_x86_64_aes256.exe"
} finally {
    Pop-Location
}
