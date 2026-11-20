@echo off
REM ===========================================================================
REM  Build MagicTower WITHOUT invoking cmake.exe (workaround).
REM
REM  Why this exists:
REM    On this machine cmake.exe now dies with STATUS_ILLEGAL_INSTRUCTION
REM    (exit -1073741819 / segfault) even for `cmake --version`. build.bat
REM    therefore cannot work at all -- it fails on its very first step.
REM
REM    Worse, build/Makefile's `cmake_check_build_system` target re-runs
REM    cmake whenever a CMakeLists glob changes (e.g. adding src/book_data.h),
REM    so a plain `mingw32-make -C build` crashes on every single build too.
REM
REM  What this does:
REM    Calls mingw32-make directly and skips the broken reconfigure check via
REM    `-o cmake_check_build_system`. GCC/ld themselves are fine.
REM
REM  Usage:  cmd /c build_make.bat       (then read the tail of _mk.log)
REM  NOTE:   keep this file ASCII-only -- cmd.exe mis-parses UTF-8 comments
REM          under some code pages (this file once had a non-ASCII REM line
REM          and cmd tried to execute a fragment of it as a command).
REM ===========================================================================

setlocal
set "CLION_BIN=D:\\CLion 2026.2.3\\bin"
set "PATH=%CLION_BIN%\\mingw\\bin;%CLION_BIN%\\cmake\\win\\x64\\bin;%PATH%"
cd /d "%~dp0"

mingw32-make -C build -o cmake_check_build_system -j4 > _mk.log 2>&1
set "MAKE_RC=%ERRORLEVEL%"
echo MAKE_EXIT=%MAKE_RC% >> _mk.log

if not "%MAKE_RC%"=="0" (
    echo [ERROR] build_make.bat failed, see _mk.log
    exit /b %MAKE_RC%
)

echo Build OK: bin\\magictower_core.template_debug.x86_64.dll
exit /b 0
