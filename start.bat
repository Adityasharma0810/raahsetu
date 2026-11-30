@echo off
REM ============================================================================
REM RaahSetu one-command launcher for Windows (double-click or run from cmd)
REM
REM   start.bat          -> install packages, then run the app on a device
REM   start.bat apk      -> install packages, then build the debug APK
REM   start.bat test     -> install packages, then run all tests
REM
REM Build settings come from env.json (a copy of env.example.json). Flutter
REM compiles them into the APK; the app cannot read .env files at runtime.
REM If Flutter/JDK/Android SDK are not installed system-wide, the script uses
REM the bundled offline toolchain in ..\.tooling (if present).
REM ============================================================================
setlocal
cd /d "%~dp0"

REM --- 1. Find the toolchain --------------------------------------------------
if exist "..\.tooling\flutter\bin" (
  set "PATH=%CD%\..\.tooling\flutter\bin;%PATH%"
  set "PUB_CACHE=%CD%\..\.tooling\pub-cache"
)
for /d %%D in ("..\.tooling\jdk17\*") do set "JAVA_HOME=%%D"
if exist "..\.tooling\android-sdk" (
  set "ANDROID_HOME=%CD%\..\.tooling\android-sdk"
  set "ANDROID_SDK_ROOT=%CD%\..\.tooling\android-sdk"
)

where flutter >nul 2>nul
if errorlevel 1 (
  echo ERROR: Flutter was not found.
  echo Install Flutter 3.50+ first: https://docs.flutter.dev/get-started/install
  pause
  exit /b 1
)

set "MODE=%1"
if "%MODE%"=="" set "MODE=run"

REM --- 2. Build configuration -------------------------------------------------
set "CONFIG_FILE=env.json"
set "DART_DEFINE_ARGS="
if /i not "%MODE%"=="test" (
  if not exist "%CONFIG_FILE%" (
    echo ERROR: env.json is missing.
    echo Copy env.example.json to env.json, fill in the values, then re-run.
    echo Use only the Supabase anon/publishable key - never a service_role key.
    goto fail
  )
  findstr /i /c:"service_role" "%CONFIG_FILE%" >nul
  if not errorlevel 1 (
    echo ERROR: env.json appears to contain a service_role key.
    echo Only the anon/publishable key belongs in env.json.
    goto fail
  )
  set "DART_DEFINE_ARGS=--dart-define-from-file=%CONFIG_FILE%"
)

REM --- 3. Install everything the app needs ------------------------------------
echo ==^> Checking the app requirements (see requirements.txt)...
call flutter pub get
if errorlevel 1 goto fail

REM --- 4. Do what was asked ----------------------------------------------------
if /i "%MODE%"=="apk" (
  echo ==^> Building the debug APK...
  call flutter build apk --debug %DART_DEFINE_ARGS%
  if errorlevel 1 goto fail
  echo.
  echo DONE. Your APK is here:
  echo   build\app\outputs\flutter-apk\app-debug.apk
  echo Copy it to any Android phone and tap it to install.
  goto end
)
if /i "%MODE%"=="test" (
  echo ==^> Running all tests...
  call flutter test
  if errorlevel 1 goto fail
  goto end
)

echo ==^> Looking for a connected Android device...
call flutter devices | findstr /i "android" >nul
if errorlevel 1 (
  echo.
  echo No Android device or emulator was detected.
  echo Plug in a phone with USB debugging on, or start an emulator, then run start.bat again.
  echo.
  echo No device handy? Build an APK instead:  start.bat apk
  goto end
)
echo ==^> Starting RaahSetu (first build can take a few minutes)...
call flutter run %DART_DEFINE_ARGS%
goto end

:fail
echo.
echo Something went wrong. Read the messages above.
pause

:end
endlocal
