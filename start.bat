@echo off
REM ============================================================================
REM RaahSetu one-command launcher for Windows (double-click or run from cmd)
REM
REM   start.bat          -> install packages, then run the app on a device
REM   start.bat apk      -> install packages, then build the debug APK
REM   start.bat test     -> install packages, then run all tests
REM
REM If Flutter/JDK/Android SDK are not installed system-wide, the script
REM automatically uses the bundled offline toolchain in ..\.tooling (if present).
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

REM Read only the client-safe Supabase values. Never pass database or signing secrets.
if exist "backend\.env" (
  for /f "usebackq tokens=1,* delims==" %%A in ("backend\.env") do (
    if "%%A"=="SUPABASE_URL" if not defined SUPABASE_URL set "SUPABASE_URL=%%B"
    if "%%A"=="SUPABASE_ANON_KEY" if not defined SUPABASE_ANON_KEY set "SUPABASE_ANON_KEY=%%B"
  )
)
set "DART_DEFINE_ARGS="
if defined RAAHSETU_API_BASE_URL set "DART_DEFINE_ARGS=%DART_DEFINE_ARGS% --dart-define=API_BASE_URL=%RAAHSETU_API_BASE_URL%"
if defined SUPABASE_URL set "DART_DEFINE_ARGS=%DART_DEFINE_ARGS% --dart-define=SUPABASE_URL=%SUPABASE_URL%"
if defined SUPABASE_ANON_KEY set "DART_DEFINE_ARGS=%DART_DEFINE_ARGS% --dart-define=SUPABASE_ANON_KEY=%SUPABASE_ANON_KEY%"
if not defined RAAHSETU_API_BASE_URL echo INFO: RAAHSETU_API_BASE_URL is not set; using http://10.0.2.2:8000 (Android emulator). The backend must be running for API-backed screens.
if not defined SUPABASE_URL echo WARNING: SUPABASE_URL is not set; live sign-in is unavailable.
if not defined SUPABASE_ANON_KEY echo WARNING: SUPABASE_ANON_KEY is not set; live sign-in is unavailable.

REM --- 2. Install everything the app needs ------------------------------------
echo ==^> Checking the app requirements (see requirements.txt)...
call flutter pub get
if errorlevel 1 goto fail

REM --- 3. Do what was asked ----------------------------------------------------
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
