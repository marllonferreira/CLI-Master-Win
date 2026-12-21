@echo off
title Gerar Pacote Offline - CLI Master Win
set "PKG_SCRIPT=%~dp0Gerar-Pacote.ps1"
if not exist "%PKG_SCRIPT%" (
    echo [ERRO] Arquivo Gerar-Pacote.ps1 nao encontrado na mesma pasta.
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PKG_SCRIPT%"
echo.
pause
