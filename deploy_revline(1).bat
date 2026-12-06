@echo off
setlocal
cd /d "%~dp0"

echo ==========================================
echo        REVLINE ADMIN DEPLOY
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

if not exist "hosting_bundle\console" mkdir "hosting_bundle\console"

echo.
echo [1/3] Building Flutter Web release for /console/...
flutter build web --release --base-href /console/
if errorlevel 1 (
  echo BUILD FAILED. Nothing was deployed.
  pause
  exit /b 1
)

echo.
echo [2/3] Copying build files to hosting_bundle\console...
robocopy "build\web" "hosting_bundle\console" /E /PURGE
if errorlevel 8 (
  echo COPY FAILED. Nothing was deployed.
  pause
  exit /b 1
)

echo.
echo [3/3] Deploying REVLINE Hosting target...
firebase deploy --only hosting:revline
if errorlevel 1 (
  echo DEPLOY FAILED.
  pause
  exit /b 1
)

echo.
echo SUCCESS! REVLINE Admin updated.
echo Landing page remains in hosting_bundle root.
echo https://revline.web.app/console/
echo.
pause
endlocal
