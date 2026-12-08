@echo off
set QEMU=C:\msys64\ucrt64\bin\qemu-system-i386.exe
set PYTHON=C:\Python314\python.exe
if not exist "%PYTHON%" set PYTHON=python

if not exist "%QEMU%" (
    echo QEMU not found at %QEMU%
    pause
    exit /b 1
)

echo ================================================================
echo  RUTHWIN OS - ALL-IN-ONE LAUNCHER (YouTube + Chrome + Camera + Lab)
echo ================================================================
echo Starting unified COM1 bridge (YTUBE + Chrome + HD Camera)...
start "RUTHWIN Unified Bridge" cmd /k ""%PYTHON%" ytube_bridge.py %*"
ping -n 2 127.0.0.1 >nul

echo Launching QEMU with SB16, PC Speaker, and COM1 Unified Bridge...
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -serial tcp:127.0.0.1:23456,server,nowait -boot a
