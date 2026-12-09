@echo off
title ControlRAM - Svuota Tutto (WSL, Container, VAD e Kernel)
cd /d "%~dp0engine"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0engine\deep-purge-cli.ps1"
