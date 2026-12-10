@echo off
setlocal
cd /d "%~dp0"

echo ==========================================
echo    REVLINE WEBSITE + ADMIN DEPLOY
 echo ==========================================

where flutter >nul 2>nul
if errorlevel 1 (
  echo ERROR: Flutter was not found in PATH.
  echo Run this file from a computer with Flutter installed and PATH configured.
  pause
  exit /b 1
)

where firebase >nul 2>nul
if errorlevel 1 (
  echo ERROR: Firebase CLI was not found in PATH.
  echo Install Firebase CLI or configure PATH first.
  pause
  exit /b 1
)

echo.
echo [1/2] Building the website and Admin into build\web...
flutter build web --release --no-web-resources-cdn
if errorlevel 1 (
  echo BUILD FAILED. Nothing was deployed.
  pause
  exit /b 1
)

echo.
echo [2/2] Deploying REVLINE Hosting target...
firebase deploy --only hosting:revline
if errorlevel 1 (
  echo DEPLOY FAILED.
  pause
  exit /b 1
)

echo.
echo SUCCESS! REVLINE updated.
echo Website: https://revline.web.app/
echo Admin:   https://revline.web.app/console/
echo.
pause
endlocal
