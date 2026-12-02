@echo off
title ControlRAM - Ispettore Dettagliato Windows Defender
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "ENG=%~dp0engine"

:loop
cls
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%ENG%\defender-inspector.ps1"
echo.
echo ================================================================================
echo   AZIONI RAPIDE DEFENDER
echo   [1] Aggiorna report dettagliato
echo   [2] Analisi Profonda 5s (UAC - mostra FILE, CARTELLE ed ESTENSIONI esatte)
echo   [3] Applica Limite Lento 10%% + Priorita Bassa + Stop Cache/Catchup (UAC)
echo   [4] Ferma scansioni MpCmdRun attive + Cap 5%% (UAC)
echo   [5] Metti Real-Time in PAUSA 10 minuti - ripristino automatico (UAC)
echo   [6] Riattiva Real-Time subito con limite 10%% (UAC)
echo   [0] Esci
echo ================================================================================
set "ACT="
set /p "ACT=Scegli un'opzione [1-6, 0 per uscire]: "

if "%ACT%"=="0" goto :eof
if "%ACT%"=="" goto :loop
if "%ACT%"=="1" goto :loop
if "%ACT%"=="2" (
    echo.
    echo Avvio Analisi Profonda 5 secondi come Amministratore ^(conferma UAC^)...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PS%' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%ENG%\defender-inspector.ps1\"','-DeepTrace','-PauseAtEnd'"
    goto :loop
)
if "%ACT%"=="3" (
    echo.
    echo Applicazione Limite 10%% Lento ^(conferma UAC^)...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PS%' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%ENG%\apply-defender-limit.ps1\"','-Action','Slow10','-MaxCpu','10'"
    timeout /t 1 /nobreak >nul
    goto :loop
)
if "%ACT%"=="4" (
    echo.
    echo Arresto scansioni attive e riduzione a 5%% ^(conferma UAC^)...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PS%' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%ENG%\apply-defender-limit.ps1\"','-Action','StopScan','-MaxCpu','5'"
    timeout /t 1 /nobreak >nul
    goto :loop
)
if "%ACT%"=="5" (
    echo.
    echo Sospensione Real-Time per 10 minuti ^(conferma UAC^)...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PS%' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%ENG%\apply-defender-limit.ps1\"','-Action','Pause10Min','-MaxCpu','10'"
    timeout /t 1 /nobreak >nul
    goto :loop
)
if "%ACT%"=="6" (
    echo.
    echo Riattivazione Real-Time con limite 10%% ^(conferma UAC^)...
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PS%' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%ENG%\apply-defender-limit.ps1\"','-Action','ResumeRealtime','-MaxCpu','10'"
    timeout /t 1 /nobreak >nul
    goto :loop
)
goto :loop
