@echo off
REM ================================================================
REM RUTHWIN OS (GMU OS 0.1) - Single-Command Windows Build
REM Builds bootloader, kernel, NASM apps (.BIN & YTUBE.APP),
REM 16-bit C apps (LAB.BIN, GMUINFO.BIN, LEAPYEAR.BIN),
REM offline YTUBE demo clip, and FAT12 floppy images without admin!
REM ================================================================
setlocal enabledelayedexpansion

set NASM=nasm.exe
where nasm >nul 2>&1 || set NASM=C:\msys64\usr\bin\nasm.exe
if not exist "%NASM%" (
    echo [ERROR] nasm.exe not found on PATH or C:\msys64\usr\bin\nasm.exe
    exit /b 1
)

set PYTHON=python
if exist C:\Python314\python.exe set PYTHON=C:\Python314\python.exe

set CLANG=C:\msys64\ucrt64\bin\clang.exe
set LLD=C:\msys64\ucrt64\bin\ld.lld.exe
where clang >nul 2>&1 && for /f "delims=" %%p in ('where clang') do set CLANG=%%p
where ld.lld >nul 2>&1 && for /f "delims=" %%p in ('where ld.lld') do set LLD=%%p

echo [1/5] Assembling bootloader...
"%NASM%" -O0 -f bin -o source\bootload\bootload.bin source\bootload\bootload.asm
if errorlevel 1 exit /b 1

echo [2/5] Assembling RUTHWIN OS kernel...
pushd source
"%NASM%" -O0 -f bin -o kernel.bin kernel.asm
if errorlevel 1 (popd & exit /b 1)
popd

echo [3/5] Assembling NASM applications...
pushd programs
for %%f in (*.asm) do (
    if /I "%%~nf"=="ytube" (
        "%NASM%" -O0 -f bin "%%f" -o YTUBE.APP
    ) else if /I "%%~nf"=="chrome" (
        "%NASM%" -O0 -f bin "%%f" -o CHROME.APP
    ) else (
        "%NASM%" -O0 -f bin "%%f" -o "%%~nf.bin"
    )
    if errorlevel 1 (popd & exit /b 1)
)
popd

echo [4/5] Compiling 16-bit C applications (Command Lab ^& examples)...
if exist "%CLANG%" if exist "%LLD%" (
    if not exist c_src\build mkdir c_src\build
    for %%c in (c_src\examples\*.c) do (
        for /f "usebackq delims=" %%u in (`powershell -NoProfile -Command "'%%~nc'.ToUpper()"`) do set "UP=%%u"
        "%CLANG%" --target=i386-unknown-elf -m16 -march=i386 -ffreestanding -fno-builtin -fno-pic -fno-pie -fno-stack-protector -fno-asynchronous-unwind-tables -fomit-frame-pointer -Os -nostdlib -Wall -Wextra -I c_src\include -c "%%c" -o "c_src\build\%%~nc.o"
        if errorlevel 1 exit /b 1
        "%LLD%" -m elf_i386 -T c_src\gmu16.ld -o "c_src\build\!UP!.BIN" "c_src\build\%%~nc.o"
        if errorlevel 1 exit /b 1
        copy /Y "c_src\build\!UP!.BIN" "programs\!UP!.BIN" >nul
        echo     built programs\!UP!.BIN
    )
) else (
    echo     [INFO] clang/ld.lld not found; copying prebuilt binaries from c_src\prebuilt\
    if exist c_src\prebuilt\*.BIN copy /Y c_src\prebuilt\*.BIN programs\ >nul
)

if not exist programs\YTDEMO.DAT (
    "%PYTHON%" ytube_bridge.py --export-offline programs\YTDEMO.DAT 2>nul
)

echo [5/5] Building 1.44 MB FAT12 floppy images...
"%PYTHON%" tools\mkfloppy.py
if errorlevel 1 exit /b 1

echo ================================================================
echo  Build complete:
echo    disk_images\gmuos.flp
echo    disk_images\gmuos.week9-10-complete.flp
echo ================================================================
