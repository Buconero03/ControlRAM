@echo off
title ControlRAM - Ispettore Attivita Windows Defender
cd /d "%~dp0engine"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0engine\defender-inspector.ps1"
echo.
pause
