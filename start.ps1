# ============================================================================
# RaahSetu one-command launcher for PowerShell
#
#   .\start.ps1          -> install packages, then run the app on a device
#   .\start.ps1 apk      -> install packages, then build the debug APK
#   .\start.ps1 test     -> install packages, then run all tests
#
# Build settings come from env.json (a copy of env.example.json). Flutter
# compiles them into the APK; the app cannot read .env files at runtime.
# If Flutter/JDK/Android SDK are not installed system-wide, the script uses
# the bundled offline toolchain in ..\.tooling (if present).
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

# --- 2. Build configuration ---------------------------------------------------
$configFile = Join-Path $PSScriptRoot "env.json"
$dartDefineArgs = @()
if ($mode.ToLower() -ne "test") {
  if (-not (Test-Path $configFile)) {
    Write-Host "ERROR: env.json is missing." -ForegroundColor Red
    Write-Host "Copy env.example.json to env.json, fill in the values, then re-run."
    Write-Host "Use only the Supabase anon/publishable key; never a service_role key."
    exit 1
  }
  if (Select-String -Path $configFile -Pattern 'service_role' -Quiet) {
    Write-Host "ERROR: env.json appears to contain a service_role key." -ForegroundColor Red
    Write-Host "Only the anon/publishable key belongs in env.json."
    exit 1
  }
  $dartDefineArgs += "--dart-define-from-file=$configFile"
}

# --- 3. Install everything the app needs --------------------------------------
Write-Host "==> Checking the app requirements (see requirements.txt)..."
flutter pub get
if ($LASTEXITCODE -ne 0) { Write-Host "pub get failed - read the messages above." -ForegroundColor Red; exit 1 }

# --- 4. Do what was asked -------------------------------------------------------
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
