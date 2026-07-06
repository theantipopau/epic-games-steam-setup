@echo off
chcp 65001 >nul
title Epic Games -> Steam Setup Wizard
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup-EpicGameForSteam.ps1"
echo.
pause
