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
echo       RUTHWIN OS - YTUBE VIDEO BRIDGE & EMULATOR LAUNCHER
echo ================================================================
echo Starting ytube_bridge.py (pass optional URL/search as arguments)...
start "RUTHWIN YTUBE Bridge" cmd /k ""%PYTHON%" ytube_bridge.py %*"

echo Launching QEMU with Sound Blaster 16, PC Speaker, and COM1 Serial...
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -serial tcp:127.0.0.1:23456,server,nowait -boot a
