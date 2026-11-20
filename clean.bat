@echo off
REM ASCII only - cmd.exe mis-parses UTF-8 comments on some code pages.
setlocal
cd /d "%~dp0"
echo [clean] removing build output ...
if exist "build" rmdir /s /q "build"
if exist "build-release" rmdir /s /q "build-release"
if exist "bin\magictower_core.template_debug.x86_64.dll" del /q "bin\magictower_core.template_debug.x86_64.dll"
if exist "bin\magictower_core.template_release.x86_64.dll" del /q "bin\magictower_core.template_release.x86_64.dll"
if exist "build_log.txt" del /q "build_log.txt"
echo [clean] done. Run build.bat to reconfigure.
exit /b 0
