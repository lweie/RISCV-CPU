@echo off
setlocal
python -B "%~dp0arcade_host.py" %*
if errorlevel 1 (
    pause
    exit /b 1
)
