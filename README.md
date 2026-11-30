# RaahSetu 🚚

**Connecting Every Load. Completing Every Journey.**

RaahSetu is a Flutter app for rural freight. It has two sides in one app:

| Side | Who uses it | What they do |
|---|---|---|
| **Requester** | farmers, traders, shops, warehouses, small factories — anyone with goods | post a freight request, review transporters, track delivery, see a transparent price |
| **Porter** | truck / tempo / tractor owners | find loads, claim a trip with one of their vehicles, update trip status, see earnings |

Core data (profiles, vehicles, shipments, trips and bookings) comes from the
FastAPI backend in `backend/`. Supabase supplies live sign-in/sign-up.
Pricing, route optimisation, live GPS, pooling and return-load suggestions are
still illustrative/local.

---

## Configure the app first (required)

Flutter **compiles** build-time settings into the APK. The app cannot read
`.env` or `.json` files at runtime, so a build made without Supabase values
will always show "Supabase not configured" on the phone.

From the repo root:

```bash
cp env.example.json env.json
```

Edit `env.json` (it is git-ignored — never commit it):

| Key | Value |
|---|---|
| `API_BASE_URL` | `http://localhost:8000` for a USB-connected phone, `http://10.0.2.2:8000` for the Android emulator, or your computer's LAN IP for Wi-Fi |
| `SUPABASE_URL` | your project URL, e.g. `https://<project-ref>.supabase.co`. It must be the **same project** the backend uses |
| `SUPABASE_ANON_KEY` | the Supabase **anon / publishable** key (`sb_publishable_...`) |

> **Never put a `service_role` key, database password, or JWT signing secret
> in `env.json`.** Those belong only in the backend's local `backend/.env`.
> The launcher scripts refuse to build if `env.json` mentions `service_role`.
> In debug builds the app logs only whether each value is set, never its value.

---

## 🚀 Start it with ONE command

**On Windows (PowerShell):**

```powershell
.\start.ps1
```

**On Linux / macOS / Git Bash:**

```bash
./start.sh
```

The script checks Flutter, installs packages, and launches the app. It **fails
with a clear message if `env.json` is missing**, telling you to copy
`env.example.json`. Build/run modes pass `--dart-define-from-file=env.json`.

### Other commands

| Command | What it does |
|---|---|
| `.\start.ps1` / `./start.sh` | run the app on a phone/emulator |
| `.\start.ps1 apk` / `./start.sh apk` | build the installable debug APK |
| `.\start.ps1 test` / `./start.sh test` | run the Flutter test suite (does not need `env.json`) |

After an APK build the file is at
`build/app/outputs/flutter-apk/app-debug.apk`.

### First time only

1. Flutter SDK 3.50+ → <https://docs.flutter.dev/get-started/install>
2. Android Studio → <https://developer.android.com/studio>
3. Run `flutter doctor` and `flutter doctor --android-licenses`

The exact toolchain and package versions are in **`requirements.txt`**.

---

## 📱 Real phone over USB

Use these steps when the phone is connected with USB debugging enabled.
`adb reverse` makes `localhost:8000` on the phone reach the backend on your
computer.

**Terminal 1 — backend (from the repo root):**

```bash
adb reverse tcp:8000 tcp:8000
cd backend && .venv_macos/bin/python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Keep `API_BASE_URL=http://localhost:8000` in `env.json` for this setup.
(On macOS/Linux you may use your own venv path instead of `.venv_macos`.)

**Terminal 2 — build and install (from the repo root):**

```bash
flutter build apk --debug --target-platform android-arm64 --dart-define-from-file=env.json
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Any change to `env.json` requires a rebuild — the values are baked into the
APK. The simpler `./start.sh apk` / `.\start.ps1 apk` commands do the same
build with a different Android target selection.

---

## 🧰 Project map

```
raahsetu/
├── env.example.json          ← copy to env.json and fill in (git-ignored)
├── start.sh / start.ps1 / start.bat ← one-command launcher
├── requirements.txt          ← toolchain + package versions
├── pubspec.yaml              ← Flutter package list
├── backend/                  ← FastAPI + PostgreSQL API
├── test/                     ← widget + API-backed provider tests
└── lib/
    ├── main.dart             ← app entry point, Supabase init, config error screen
    ├── core/config/          ← build-time AppConfig
    ├── core/constants/       ← API base URL, colours, spacing, formatters
    ├── models/               ← data shapes (request, trip, porter, …)
    ├── data/repositories/    ← typed HTTP clients for the backend API
    ├── providers/            ← Riverpod state shared by both dashboards
    ├── screens/
    │   ├── requester/
    │   ├── porter/
    │   ├── shared/
    │   └── splash/ welcome/
    └── widgets/              ← reusable cards, charts and map painter
```

Both dashboards read the same Riverpod state. A requester's published shipment
is fetched from `GET /api/shipments`; a porter's claim creates a trip through
`POST /api/trips`. There is no in-memory fake backend in the app.

---

## 🧪 Tests & quality checks

```bash
flutter analyze --no-pub
flutter test
cd backend && .venv_macos/bin/python -m pytest tests -v
```

Golden screenshots are compared only with
`flutter test --dart-define=GOLDEN_COMPARE=true`; plain `flutter test` renders
every screen at 360 px and 412 px without pixel comparison. Regenerate them
with `flutter test test/golden_screens_test.dart --update-goldens`.

---

## ⚠️ What is still simulated

- **Distances, ETAs, prices and earnings** — local formulas, labelled illustrative
- **Live tracking and road deviations** — local UI animations/scenarios
- **Quantum optimiser (QCG-DPD)** — scripted animation, no solver contacted
- **Direct porter assignment, re-optimisation, pooling, return-load suggestions** —
  no backend endpoint exists; the app now fails loudly instead of claiming success
- **Calls, SMS, payments, receipts** — demo dialogs only

Notification read state is kept locally; there is no notification persistence
endpoint yet.

---

## Full-stack development

### Backend setup

**Windows (PowerShell):**

```powershell
cd backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env: set DATABASE_URL and SUPABASE_URL.
.\.venv\Scripts\python.exe manage_db.py
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

**macOS/Linux/Git Bash:**

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
cp .env.example .env
# Edit .env: set DATABASE_URL and SUPABASE_URL.
python manage_db.py
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

`backend/.env.example` documents every supported setting, including
`SUPABASE_URL`, `SUPABASE_JWKS_URL`, `SUPABASE_JWT_ISSUER`, the JWT secret and
audience, `AUTH_DEV_MODE`, and `CORS_ALLOWED_ORIGINS`. `AUTH_DEV_MODE=true`
bypasses JWT verification via `X-Dev-User-Id`; it is for local development only
and the server refuses to start with it when `APP_ENV=production`. With no
`CORS_ALLOWED_ORIGINS`, localhost is allowed in development and no cross-origin
requests are allowed in production.

### Frontend build

```bash
cp env.example.json env.json   # once; then fill in the three values
flutter pub get
flutter run --dart-define-from-file=env.json
# or: flutter build apk --debug --dart-define-from-file=env.json
```

Plain `flutter run` without the file still builds, but the app will show the
configuration error screen. Never use the service-role key, database password
or JWT signing secret in `env.json`.

### Without the backend / Supabase

Core API-backed screens require a running backend and will surface errors when
it is unavailable. Without Supabase credentials, live sign-in/sign-up is
unavailable; for local API work, start the backend with `AUTH_DEV_MODE=true`
and send `X-Dev-User-Id` from a client that can set headers.

---

## 🛠 Troubleshooting

| Symptom | Fix |
|---|---|
| "Supabase not configured" after install | The APK was built without the values. Put them in `env.json` and rebuild with `--dart-define-from-file=env.json`, then reinstall. |
| 401 from the backend on every request | `SUPABASE_URL` in the app's `env.json` and in `backend/.env` must point to the **same Supabase project**; otherwise the JWT audience/issuer will not match. |
| No requests reaching the backend from a USB phone | Run `adb reverse tcp:8000 tcp:8000` and keep `API_BASE_URL=http://localhost:8000` in `env.json`. |
| "Email not confirmed" on login | Confirm the user in Supabase Auth, or disable email confirmation in Supabase Auth settings for local testing. |
| Launcher says `env.json is missing` | Copy `env.example.json` to `env.json` in the repo root and fill in the values. |
| Launcher rejects `env.json` | It contains `service_role`; use only the anon/publishable key. |
