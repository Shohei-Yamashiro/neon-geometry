@echo off
rem Exports the browser build (see export_web.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0export_web.ps1" %*
