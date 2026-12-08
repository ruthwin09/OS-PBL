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
echo       RUTHWIN OS - GOOGLE CHROME WEB BROWSER (AUTO-LAUNCH)
echo ================================================================
echo Starting unified host bridge (ytube_bridge.py / Chrome CDP)...
start "RUTHWIN Internet Bridge" cmd /k ""%PYTHON%" ytube_bridge.py %*"
ping -n 2 127.0.0.1 >nul

echo Launching QEMU directly into CHROME Web Browser...
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -serial tcp:127.0.0.1:23456,server,nowait -smbios type=11,value=RUTHWIN_AUTO=CHROME -boot a
