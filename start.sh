#!/usr/bin/env bash
# ============================================================================
# RaahSetu one-command launcher (Linux / macOS / Git Bash on Windows)
#
#   ./start.sh          -> install packages, then run the app on a device
#   ./start.sh apk      -> install packages, then build the debug APK
#   ./start.sh test     -> install packages, then run all tests
#
# If Flutter/JDK/Android SDK are not installed system-wide, the script
# automatically uses the bundled offline toolchain in ../.tooling (if present).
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

# Load only client-safe Supabase values. Never source the backend .env: it also
# contains database credentials and JWT signing secrets.
BACKEND_ENV="$(dirname "$0")/backend/.env"
if [ -f "$BACKEND_ENV" ]; then
  while IFS='=' read -r key value || [ -n "$key" ]; do
    case "$key" in
      SUPABASE_URL|SUPABASE_ANON_KEY)
        if [ -z "${!key:-}" ]; then
          value="${value%$'\r'}"
          value="${value#\"}"; value="${value%\"}"
          value="${value#\'}"; value="${value%\'}"
          printf -v "$key" '%s' "$value"
          export "$key"
        fi
        ;;
    esac
  done < "$BACKEND_ENV"
fi

DART_DEFINE_ARGS=()
[ -n "${RAAHSETU_API_BASE_URL:-}" ] && DART_DEFINE_ARGS+=("--dart-define=API_BASE_URL=$RAAHSETU_API_BASE_URL")
[ -n "${SUPABASE_URL:-}" ] && DART_DEFINE_ARGS+=("--dart-define=SUPABASE_URL=$SUPABASE_URL")
[ -n "${SUPABASE_ANON_KEY:-}" ] && DART_DEFINE_ARGS+=("--dart-define=SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY")
if [ -z "${RAAHSETU_API_BASE_URL:-}" ]; then
  echo "INFO: RAAHSETU_API_BASE_URL is not set; using http://10.0.2.2:8000 (Android emulator). Set it for web/desktop or a physical device. The backend must be running for API-backed screens."
fi
if [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_ANON_KEY:-}" ]; then
  echo "WARNING: SUPABASE_URL and SUPABASE_ANON_KEY are not set; live sign-in is unavailable."
fi

# --- 2. Install everything the app needs ------------------------------------
echo "==> Checking the app requirements (see requirements.txt)..."
flutter pub get

# --- 3. Do what was asked ----------------------------------------------------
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
