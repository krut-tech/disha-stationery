@echo off
setlocal
cd /d "%~dp0"
if not exist dart_defines.json (
  echo Copy dart_defines.example.json to dart_defines.json and set the project URL and public key.
  goto failed
)
if not exist "build\windows\x64\runner\Release\disha_app.exe" goto build
if /i "%~1"=="rebuild" goto build
goto startapp
:build
where flutter >nul 2>&1
if errorlevel 1 (
  echo Install Flutter stable and Visual Studio Desktop development with C++ first.
  goto failed
)
if not exist windows\CMakeLists.txt (
  call flutter create --no-pub --platforms=windows --project-name disha_app .
  if errorlevel 1 goto failed
)
copy /Y assets\disha.ico windows\runner\resources\app_icon.ico >nul
call flutter pub get
if errorlevel 1 goto failed
call flutter build windows --release --dart-define-from-file=dart_defines.json
if errorlevel 1 goto failed
:startapp
if not exist "build\windows\x64\runner\Release\disha_app.exe" goto failed
start "" "build\windows\x64\runner\Release\disha_app.exe"
exit /b 0
:failed
echo Disha could not start. Review the message above.
pause
exit /b 1
