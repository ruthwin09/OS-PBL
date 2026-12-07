@echo off
set QEMU=C:\msys64\ucrt64\bin\qemu-system-i386.exe
if not exist "%QEMU%" (
    echo QEMU not found at %QEMU%
    pause
    exit /b 1
)

echo Starting RUTHWIN OS in QEMU (Sound Blaster 16 + PC Speaker + COM1 Serial enabled)...
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -serial tcp:127.0.0.1:23456,server,nowait -boot a
