@echo off
setlocal
cd /d "%~dp0"
where docker >nul 2>nul
if errorlevel 1 (
  echo Docker was not found. Install and start Docker Desktop first.
  pause
  exit /b 1
)
docker info >nul 2>nul
if errorlevel 1 (
  echo Docker Desktop is not running. Start Docker Desktop and try again.
  pause
  exit /b 1
)
echo Starting Satata Lab App...
docker compose up -d --build
if errorlevel 1 (
  echo.
  echo Startup failed. Review the Docker output above.
  pause
  exit /b 1
)
echo.
echo Satata Lab App is available at http://localhost:8080
echo Other LAN PCs can use http://SERVER-IP:8080
start "" http://localhost:8080
pause
