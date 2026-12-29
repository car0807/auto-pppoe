@echo off
setlocal
set "APP=%LOCALAPPDATA%\AutoPPPoE\app\AutoPPPoE.exe"
if exist "%APP%" (
    start "" "%APP%" Manager
) else (
    start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0src\Manager.ps1" -Setup
)
