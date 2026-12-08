@echo off
rem Serves the browser build on http://localhost:8060/ (see serve-web.ps1). Close the window to stop.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve-web.ps1" %*
