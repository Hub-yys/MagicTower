@echo off
REM ===========================================================================
REM  Build MagicTower GDExtension (Debug).
REM  NOTE: keep this file ASCII-only. cmd.exe mis-parses UTF-8 comments under
REM        some code pages and produces spurious errors.
REM ===========================================================================

setlocal
cd /d "%~dp0"

set "CLION_BIN=D:\CLion 2026.2.3\bin"
set "MINGW=%CLION_BIN%\mingw\bin"
set "CMAKE_EXE=%CLION_BIN%\cmake\win\x64\bin\cmake.exe"
set "PATH=%MINGW%;%CLION_BIN%\cmake\win\x64\bin;%PATH%"

REM ---------------------------------------------------------------------------
REM  About killing Godot:
REM  Windows cannot overwrite a DLL that is loaded by a running process, so the
REM  link step fails while the game is running. The old version of this script
REM  killed every Godot process up front, on every build -- that meant pressing
REM  Run in CLion (which triggers Build Before Run -> this script) silently
REM  killed a game window that was already open, with no error in its log at
REM  all (taskkill /F writes nothing). That was reported as "the game just
REM  vanished".
REM
REM  Now we only kill when it is actually necessary:
REM    1. try the build unmodified -- a no-op incremental build succeeds even
REM       while the game is running, and nothing gets killed;
REM    2. only if the build FAILED do we close Godot (and only the Godot
REM       processes whose command line points at *this* project), then retry.
REM ---------------------------------------------------------------------------

if exist "build\Makefile" goto build

echo [configure] generating CMake project ...
"%CMAKE_EXE%" -S . -B build -G "MinGW Makefiles" "-DCMAKE_BUILD_TYPE=Debug" "-DCMAKE_C_COMPILER=D:/CLion 2026.2.3/bin/mingw/bin/gcc.exe" "-DCMAKE_CXX_COMPILER=D:/CLion 2026.2.3/bin/mingw/bin/g++.exe" "-DCMAKE_MAKE_PROGRAM=D:/CLion 2026.2.3/bin/mingw/bin/mingw32-make.exe" "-DGODOTCPP_TARGET=template_debug" "-DGODOTCPP_USE_STATIC_CPP=OFF" "-DGODOTCPP_CUSTOM_API_FILE=%CD:\=/%/godot-cpp/gdextension/extension_api-4-7.json" "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON"
if errorlevel 1 (
    echo [ERROR] CMake configure failed.
    exit /b 1
)

:build
echo [build] compiling ...
"%CMAKE_EXE%" --build build --parallel 16
if not errorlevel 1 goto ok

echo [build] link failed -- Godot is probably holding the DLL. Closing it and retrying ...
call :kill_project_godot
"%CMAKE_EXE%" --build build --parallel 16
if errorlevel 1 (
    echo [ERROR] Build failed.
    exit /b 1
)

:ok
if not exist "bin\libwinpthread-1.dll" copy /y "%MINGW%\libwinpthread-1.dll" "bin\" >nul 2>&1
if not exist "bin\libstdc++-6.dll"     copy /y "%MINGW%\libstdc++-6.dll"     "bin\" >nul 2>&1
if not exist "bin\libgcc_s_seh-1.dll"  copy /y "%MINGW%\libgcc_s_seh-1.dll"  "bin\" >nul 2>&1

echo.
echo Build OK: bin\magictower_core.template_debug.x86_64.dll
exit /b 0


REM ---------------------------------------------------------------------------
REM  Close Godot, but ONLY the instances running THIS project.
REM  A game started from another folder must survive.
REM ---------------------------------------------------------------------------
:kill_project_godot
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\kill_project_godot.ps1" -ProjectDir "%CD%"
exit /b 0
