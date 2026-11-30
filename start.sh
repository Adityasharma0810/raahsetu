#!/usr/bin/env bash
# ============================================================================
# RaahSetu one-command launcher (Linux / macOS / Git Bash on Windows)
#
#   ./start.sh          -> install packages, then run the app on a device
#   ./start.sh apk      -> install packages, then build the debug APK
#   ./start.sh test     -> install packages, then run all tests
#
# Build settings come from env.json (a copy of env.example.json). Flutter
# compiles them into the APK; the app cannot read .env files at runtime.
# If Flutter/JDK/Android SDK are not installed system-wide, the script uses
# the bundled offline toolchain in ../.tooling (if present).
# ============================================================================
set -e
cd "$(dirname "$0")"

# --- 1. Find the toolchain --------------------------------------------------
TOOLING="$(cd .. 2>/dev/null && pwd)/.tooling"

if [ -d "$TOOLING/flutter/bin" ]; then
  export PATH="$TOOLING/flutter/bin:$PATH"
  export PUB_CACHE="$TOOLING/pub-cache"
fi
if [ -d "$TOOLING/jdk17" ]; then
  JDK_DIR="$(ls -d "$TOOLING"/jdk17/* 2>/dev/null | head -n 1)"
  [ -n "$JDK_DIR" ] && export JAVA_HOME="$JDK_DIR"
fi
if [ -d "$TOOLING/android-sdk" ]; then
  export ANDROID_HOME="$TOOLING/android-sdk"
  export ANDROID_SDK_ROOT="$TOOLING/android-sdk"
fi

command -v flutter >/dev/null 2>&1 || {
  echo "ERROR: Flutter was not found."
  echo "Install Flutter 3.50+ first: https://docs.flutter.dev/get-started/install"
  exit 1
}

MODE="${1:-run}"

# --- 2. Build configuration -------------------------------------------------
CONFIG_FILE="env.json"
DART_DEFINE_ARGS=()
if [ "$MODE" != "test" ]; then
  if [ ! -f "$CONFIG_FILE" ]; then
    echo "ERROR: env.json is missing." >&2
    echo "Copy env.example.json to env.json, fill in the values, then re-run." >&2
    echo "Use only the Supabase anon/publishable key; never a service_role key." >&2
    exit 1
  fi
  if grep -qi 'service_role' "$CONFIG_FILE"; then
    echo "ERROR: env.json appears to contain a service_role key." >&2
    echo "Only the anon/publishable key belongs in env.json." >&2
    exit 1
  fi
  DART_DEFINE_ARGS+=("--dart-define-from-file=$CONFIG_FILE")
fi

# --- 3. Install everything the app needs ------------------------------------
echo "==> Checking the app requirements (see requirements.txt)..."
flutter pub get

# --- 4. Do what was asked ---------------------------------------------------
case "$MODE" in
  apk)
    echo "==> Building the debug APK..."
    flutter build apk --debug "${DART_DEFINE_ARGS[@]}"
    echo ""
    echo "DONE. Your APK is here:"
    echo "  build/app/outputs/flutter-apk/app-debug.apk"
    echo "Copy it to any Android phone and tap it to install."
    ;;
  test)
    echo "==> Running all tests..."
    flutter test
    ;;
  run|*)
    echo "==> Looking for a connected Android device..."
    if flutter devices 2>/dev/null | grep -qi "android"; then
      echo "==> Starting RaahSetu (first build can take a few minutes)..."
      flutter run "${DART_DEFINE_ARGS[@]}"
    else
      echo ""
      echo "No Android device or emulator was detected."
      echo "Plug in a phone with USB debugging on, or start an emulator, then run ./start.sh again."
      echo ""
      echo "No device handy? Build an APK instead:  ./start.sh apk"
      exit 1
    fi
    ;;
esac
