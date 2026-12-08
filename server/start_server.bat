@echo off
title ZombiesPC Dedicated Home Server (UDP 7777)
echo Starting ZombiesPC Dedicated Home Server...
echo Edit server_config.json or pass CLI flags (e.g. --port=7777 --name="My Server") to customize.
echo.
if exist "%~dp0ZombiesPC_Server.console.exe" (
    "%~dp0ZombiesPC_Server.console.exe" --headless -- --dedicated %*
) else (
    "%~dp0ZombiesPC_Server.exe" --headless -- --dedicated %*
)
echo.
echo Server exited with code %ERRORLEVEL%.
pause
