@echo off
rem One click: reads the game data from your own LocoRoco disc image (first time only), then starts the game.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\play.ps1" %*
if errorlevel 1 pause
