@echo off
set QEMU=C:\msys64\ucrt64\bin\qemu-system-i386.exe
set PYTHON=C:\Python314\python.exe
if not exist "%PYTHON%" set PYTHON=python
start "RUTHWIN Webcam Streamer" cmd /k ""%PYTHON%" webcam_streamer.py"
"%QEMU%" -fda disk_images\gmuos.week9-10-complete.flp -serial tcp:127.0.0.1:23456,server,nowait -boot a
