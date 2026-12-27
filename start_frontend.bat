@echo off
title Twiggy Genie - Frontend (Vite)
cd /d "%~dp0frontend"

echo ============================================
echo   Twiggy Genie Frontend (Port 5173)
echo ============================================
echo.

where node >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Node.js is not installed or not on PATH!
    echo Install Node.js LTS from https://nodejs.org/
    pause
    exit /b 1
)

if not exist "node_modules" (
    echo [setup] Installing frontend packages (first run may take 1-2 min)...
    call npm install
    if errorlevel 1 (
        echo [ERROR] npm install failed. Check the error above.
        pause
        exit /b 1
    )
)

echo.
echo [ready] Starting Vite on http://localhost:5173 ...
echo.
call npm run dev
pause
