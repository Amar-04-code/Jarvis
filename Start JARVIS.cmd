@echo off
cd /d "%~dp0"
if not exist ".venv\Scripts\pythonw.exe" (
    echo Run "Setup Voice.cmd" first.
    pause
    exit /b 1
)
start "" ".venv\Scripts\pythonw.exe" "voice_app.py"
