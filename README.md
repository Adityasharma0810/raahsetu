# RaahSetu 🚚

**Connecting Every Load. Completing Every Journey.**

RaahSetu is a Flutter app for rural freight. It has two sides in one app:

| Side | Who uses it | What they do |
|---|---|---|
| **Requester** | farmers, traders, shops, warehouses, small factories — anyone with goods | post a freight request, review transporters, track delivery, see a transparent price |
| **Porter** | truck / tempo / tractor owners | find loads, claim a trip with one of their vehicles, update trip status, see earnings |

Core data (profiles, vehicles, shipments, trips and bookings) comes from the
FastAPI backend in `backend/`. Supabase supplies live sign-in/sign-up; without
Supabase credentials the API can still be exercised with local dev auth.
Pricing, route optimisation, live GPS, pooling and return-load suggestions are
still illustrative/local and are not presented as completed backend actions.

---

## 🚀 Start it with ONE command

**On Windows (PowerShell):**

```powershell
.\start.ps1
```

(or `bash start.sh` if you prefer the Git Bash version)

**On Linux / macOS / Git Bash:**

```bash
./start.sh
```

The script checks Flutter, installs packages, finds a connected device or
emulator, and launches the app. Set `RAAHSETU_API_BASE_URL` to the address of a
running backend before launching; the default is `http://10.0.2.2:8000`
(Android emulator). For web/desktop use `http://localhost:8000`, and for a
physical phone use your computer's LAN address, e.g.
`http://192.168.1.20:8000`.

The app will start without the backend, but API-backed screens will show an
error until the backend is running. See [Backend setup](#backend-setup).

### Other commands

| Command | What it does |
|---|---|
| `.\start.ps1` / `./start.sh` | run the app on a phone/emulator |
| `.\start.ps1 apk` / `./start.sh apk` | build the installable debug APK |
| `.\start.ps1 test` / `./start.sh test` | run the Flutter test suite |

After `./start.sh apk` the APK is at
`build/app/outputs/flutter-apk/app-debug.apk`.

### First time only

1. Flutter SDK 3.50+ → <https://docs.flutter.dev/get-started/install>
2. Android Studio → <https://developer.android.com/studio>
3. Run `flutter doctor` and `flutter doctor --android-licenses`

The exact toolchain and package versions are in **`requirements.txt`**.

---

## 🧰 Project map

```
raahsetu/
├── start.sh / start.ps1      ← one-command launcher
├── requirements.txt          ← toolchain + package versions
├── pubspec.yaml              ← Flutter package list
├── backend/                  ← FastAPI + PostgreSQL API
├── test/                     ← widget + API-backed provider tests
└── lib/
    ├── main.dart             ← app entry point
    ├── app/                  ← theme, navigation, bottom bars
    ├── core/                 ← colours, spacing, API config, formatters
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
flutter analyze
flutter test
cd backend && python -m pytest tests -v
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

RaahSetu includes a FastAPI + PostgreSQL backend in `backend/`. Core profile,
shipment, vehicle, trip and booking actions use this API.

### Backend setup

**Windows (PowerShell):**

```powershell
cd backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env: set DATABASE_URL; set SUPABASE_URL/SUPABASE_JWKS_URL for JWT auth.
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
# Edit .env: set DATABASE_URL; set SUPABASE_URL/SUPABASE_JWKS_URL for JWT auth.
python manage_db.py
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

`.env.example` documents every supported setting. `AUTH_DEV_MODE=true` bypasses
JWT verification via `X-Dev-User-Id`; it is for local development only and the
server refuses to start with it when `APP_ENV=production`. Configure
`CORS_ALLOWED_ORIGINS` for browser clients; with no explicit origins the server
allows localhost in development and no cross-origin requests in production.

### Frontend setup

```bash
flutter pub get

# Android emulator
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000 \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key>

# Web or desktop
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

`start.ps1`, `start.sh` and `start.bat` forward `RAAHSETU_API_BASE_URL`,
`SUPABASE_URL` and `SUPABASE_ANON_KEY` as Dart defines. They also read the two
client-safe Supabase values from `backend/.env` when present. Plain
`flutter run` does not read `.env`, so pass values with `--dart-define`. Never
use the service-role key, database password or JWT signing secret in the app.

### Without the backend / Supabase

Core API-backed screens require a running backend and will surface errors when
it is unavailable. Without Supabase credentials, live sign-in/sign-up is
unavailable; for local API work, start the backend with `AUTH_DEV_MODE=true`
and send `X-Dev-User-Id` from a client that can set headers.
