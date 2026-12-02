@echo off
setlocal
cd /d "%~dp0"
set PRODUCT_ID=%~1
if "%PRODUCT_ID%"=="" set PRODUCT_ID=fa9ef3b2340e411cb99136cb2bb586a4
if exist "EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe" (
    echo [EAC] Installing Easy Anti-Cheat EOS Service...
    "EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe" install %PRODUCT_ID%
) else (
    echo [EAC] EasyAntiCheat_EOS_Setup.exe not bundled yet ^(dev/standalone mode^).
)
endlocal
exit /b 0
