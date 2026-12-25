@echo off
title Iniciando CLI Master Win...
echo.
echo ============================================================
echo   CLI Master Win - Iniciando sistema, aguarde...
echo ============================================================
echo.
set "SCRIPT_PATH=%~dp0CLI-Master-Win.ps1"
if not exist "%SCRIPT_PATH%" (
    echo [ERRO] Arquivo CLI-Master-Win.ps1 nao encontrado na mesma pasta.
    echo Certifique-se de manter Iniciar.bat e CLI-Master-Win.ps1 juntos.
    pause
    exit /b 1
)

>nul 2>&1 echo.>"%SCRIPT_PATH%:Zone.Identifier"

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Solicitando permissao de Administrador...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile -ExecutionPolicy Bypass -STA -File \"%SCRIPT_PATH%\"' -Verb RunAs"
    exit /b 0
)

start "" /min powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%SCRIPT_PATH%"
exit /b 0
