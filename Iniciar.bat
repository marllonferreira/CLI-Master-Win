@echo off
title Iniciando CLI Master Win...
set "SCRIPT_PATH=%~dp0driver-backup.ps1"
if not exist "%SCRIPT_PATH%" (
    echo [ERRO] Arquivo driver-backup.ps1 nao encontrado na mesma pasta.
    echo Certifique-se de manter Iniciar.bat e driver-backup.ps1 juntos.
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "Unblock-File -LiteralPath $env:SCRIPT_PATH -ErrorAction SilentlyContinue"
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%SCRIPT_PATH%"
