@echo off
rem Builds dist\AltaibatSync.exe (windowed = no console, runs silently).
rem Run once on any Windows PC with Python 3.10+; copy the dist\ folder to the store PC.
cd /d "%~dp0"
python -m venv .venv || goto :err
call .venv\Scripts\activate.bat
python -m pip install -U pip || goto :err
pip install -r requirements-dev.txt || goto :err
pyinstaller --noconfirm --onefile --windowed --name AltaibatSync ^
  --hidden-import pystray._win32 --hidden-import pyodbc --hidden-import pymysql ^
  --collect-submodules sqlalchemy.dialects sync_agent.py || goto :err
copy /y config.example.json dist\config.example.json >nul
copy /y install_startup.bat dist\install_startup.bat >nul
echo.
echo Done: dist\AltaibatSync.exe
echo Next: copy config.example.json to config.json (same folder), fill it in, then run install_startup.bat
exit /b 0
:err
echo BUILD FAILED
exit /b 1
