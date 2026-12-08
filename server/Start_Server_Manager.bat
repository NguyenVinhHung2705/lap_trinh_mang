@echo off
cd /d "%~dp0.."
start "" powershell.exe -NoProfile -WindowStyle Hidden -STA -ExecutionPolicy Bypass -File "%~dp0Server_Manager.ps1"
