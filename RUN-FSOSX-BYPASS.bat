@echo off
title FSOS-X Auto-Installer ^& Requirements Bypass
:: Ridicare automata la drepturi de Administrator (Run as Admin)
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Se solicita drepturi de Administrator...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"
echo Se porneste scriptul de descarcare si modificare FSOS-X...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-FSOSX-Bypass.ps1"
echo.
pause
