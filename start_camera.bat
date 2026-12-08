@echo off
set QEMU=C:\msys64\ucrt64\bin\qemu-system-i386.exe
set PYTHON=C:\Python314\python.exe

if not exist "%PYTHON%" (
    set PYTHON=python
)

if not exist "%QEMU%" (
    echo QEMU not found at %QEMU%
    pause
    exit /b 1
)

echo ================================================================
echo       RUTHWIN OS - RETRO WEBCAM & EXACT AUDIO SYSTEM
echo ================================================================
echo 1. Launching Python Host Webcam Streamer Bridge in background...
start "RUTHWIN Webcam Streamer" cmd /k ""%PYTHON%" webcam_streamer.py"
ping -n 2 127.0.0.1 >nul

echo 2. Launching QEMU directly into HD CAMERA Mode (COM1 115200 baud)...
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -serial tcp:127.0.0.1:23456,server,nowait -smbios type=11,value=RUTHWIN_AUTO=CAMERA -boot a
