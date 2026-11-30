@echo off
rem Makes AltaibatSync.exe start (minimized to the tray) every time Windows starts.
cd /d "%~dp0"
if not exist config.json (echo Create config.json first ^(copy config.example.json^) & pause & exit /b 1)
AltaibatSync.exe --install-startup
start "" AltaibatSync.exe --minimized
echo Installed. To remove: AltaibatSync.exe --remove-startup
pause
