@echo off
title Twiggy Genie Launcher
echo ============================================
echo   Starting Twiggy Genie (Backend + Frontend)
echo ============================================
echo.

start "Twiggy Genie Backend" "%~dp0start_backend.bat"
start "Twiggy Genie Frontend" "%~dp0start_frontend.bat"

echo Both windows launched!
echo Wait for Vite to show "Local: http://localhost:5173/" and Uvicorn to show "http://127.0.0.1:8000".
echo Then open http://localhost:5173 in your browser.
echo.
pause
