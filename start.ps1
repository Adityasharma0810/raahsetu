# ============================================================================
# RaahSetu one-command launcher for PowerShell
#
#   .\start.ps1          -> install packages, then run the app on a device
#   .\start.ps1 apk      -> install packages, then build the debug APK
#   .\start.ps1 test     -> install packages, then run all tests
#
# If Flutter/JDK/Android SDK are not installed system-wide, the script
# automatically uses the bundled offline toolchain in ..\.tooling (if present).
# ============================================================================
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# --- 1. Find the toolchain ----------------------------------------------------
$tooling = Join-Path (Split-Path $PSScriptRoot -Parent) ".tooling"

if (Test-Path "$tooling\flutter\bin") {
  $env:PATH = "$tooling\flutter\bin;$env:PATH"
  $env:PUB_CACHE = "$tooling\pub-cache"
}
$jdk = Get-ChildItem "$tooling\jdk17" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if ($jdk) { $env:JAVA_HOME = $jdk.FullName }
if (Test-Path "$tooling\android-sdk") {
  $env:ANDROID_HOME = "$tooling\android-sdk"
  $env:ANDROID_SDK_ROOT = "$tooling\android-sdk"
}

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Write-Host "ERROR: Flutter was not found." -ForegroundColor Red
  Write-Host "Install Flutter 3.50+ first: https://docs.flutter.dev/get-started/install"
  exit 1
}

$mode = if ($args.Count -gt 0) { $args[0] } else { "run" }
# Keep local app credentials in backend/.env; parse only the client-safe values
# needed by Flutter. Never pass the database URL or JWT signing secret to Flutter.
$backendEnv = Join-Path $PSScriptRoot "backend\.env"
if (Test-Path $backendEnv) {
  foreach ($line in Get-Content $backendEnv) {
    if ($line -match '^\s*(SUPABASE_URL|SUPABASE_ANON_KEY)\s*=\s*(.*?)\s*$') {
      $key = $Matches[1]
      $value = $Matches[2].Trim('"').Trim("'")
      if (-not (Get-Item "Env:$key" -ErrorAction SilentlyContinue)) {
        Set-Item "Env:$key" $value
      }
    }
  }
}
$dartDefineArgs = @()
if ($env:RAAHSETU_API_BASE_URL) {
  $dartDefineArgs += "--dart-define=API_BASE_URL=$($env:RAAHSETU_API_BASE_URL)"
}
if ($env:SUPABASE_URL) {
  $dartDefineArgs += "--dart-define=SUPABASE_URL=$($env:SUPABASE_URL)"
}
if ($env:SUPABASE_ANON_KEY) {
  $dartDefineArgs += "--dart-define=SUPABASE_ANON_KEY=$($env:SUPABASE_ANON_KEY)"
}
if (-not $env:RAAHSETU_API_BASE_URL) {
  Write-Host "INFO: RAAHSETU_API_BASE_URL is not set; using http://10.0.2.2:8000 (Android emulator). Set it for web/desktop or a physical device. The backend must be running for API-backed screens." -ForegroundColor Yellow
}
if (-not $env:SUPABASE_URL -or -not $env:SUPABASE_ANON_KEY) {
  Write-Host "WARNING: SUPABASE_URL and SUPABASE_ANON_KEY are not set; live sign-in is unavailable." -ForegroundColor Yellow
}

# --- 2. Install everything the app needs --------------------------------------
Write-Host "==> Checking the app requirements (see requirements.txt)..."
flutter pub get
if ($LASTEXITCODE -ne 0) { Write-Host "pub get failed - read the messages above." -ForegroundColor Red; exit 1 }

# --- 3. Do what was asked -------------------------------------------------------
switch ($mode.ToLower()) {
  "apk" {
    Write-Host "==> Building the debug APK..."
    flutter build apk --debug @dartDefineArgs
    if ($LASTEXITCODE -ne 0) { exit 1 }
    Write-Host ""
    Write-Host "DONE. Your APK is here:" -ForegroundColor Green
    Write-Host "  build\app\outputs\flutter-apk\app-debug.apk"
    Write-Host "Copy it to any Android phone and tap it to install."
  }
  "test" {
    Write-Host "==> Running all tests..."
    flutter test
    if ($LASTEXITCODE -ne 0) { exit 1 }
  }
  default {
    Write-Host "==> Looking for a connected Android device..."
    $devices = flutter devices 2>$null | Out-String
    if ($devices -match "android") {
      Write-Host "==> Starting RaahSetu (first build can take a few minutes)..."
      flutter run @dartDefineArgs
    } else {
      Write-Host ""
      Write-Host "No Android device or emulator was detected."
      Write-Host "Plug in a phone with USB debugging on, or start an emulator, then run .\start.ps1 again."
      Write-Host ""
      Write-Host "No device handy? Build an APK instead:  .\start.ps1 apk"
    }
  }
}
