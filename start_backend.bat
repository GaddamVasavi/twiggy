@echo off
title Twiggy Genie - Backend + MCP Server
cd /d "%~dp0backend"

echo ============================================
echo   Twiggy Genie Backend + MCP (Port 8000)
echo ============================================
echo.

if not exist "%~dp0.env" (
    echo [setup] Copying .env.example to .env ...
    copy "%~dp0.env.example" "%~dp0.env" >nul
)

where python >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Python is not installed or not on PATH!
    echo Install Python 3.11+ from https://www.python.org/downloads/ and check "Add Python to PATH".
    pause
    exit /b 1
)

if not exist ".venv\Scripts\python.exe" (
    echo [setup] Creating virtual environment...
    python -m venv .venv
    if errorlevel 1 (
        echo [ERROR] Failed to create virtual environment.
        pause
        exit /b 1
    )
)

call ".venv\Scripts\activate.bat"

echo [setup] Installing backend dependencies...
pip install -r requirements.txt
if errorlevel 1 (
    echo [ERROR] pip install failed. Check the error above.
    pause
    exit /b 1
)

echo [setup] Running database migrations...
alembic upgrade head
if errorlevel 1 (
    echo [ERROR] Alembic migration failed. Check the error above.
    pause
    exit /b 1
)

if not exist "data\twiggy_genie_v1" (
    echo [setup] Importing official Twiggy Genie dataset...
    python scripts\import_dataset.py
    if errorlevel 1 (
        echo [WARNING] Dataset import failed. You can retry later with: python scripts\import_dataset.py
    )
)

echo.
echo [ready] Starting Uvicorn on http://127.0.0.1:8000 ...
echo         API Docs: http://localhost:8000/docs
echo         MCP URL : http://localhost:8000/mcp
echo.
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
pause
