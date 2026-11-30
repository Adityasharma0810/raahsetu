# RaahSetu 🚚

**Connecting Every Load. Completing Every Journey.**

RaahSetu is a **demo Android app** built with Flutter that shows how goods
move in rural India. It has two sides in one app:

| Side | Who uses it | What they do |
|---|---|---|
| **Requester** | farmers, traders, shops, warehouses, small factories — anyone with goods | post a freight request, compare transporters, track the delivery, see a transparent price |
| **Porter** | truck / tempo / tractor owners | find loads, fill empty space, run an "quantum-style" route optimiser, earn extra with return cargo |

> ⚠️ **This is a demo.** Shipment and trip examples use local sample data. The
> app can also connect to the backend and Supabase when configured. No real
> money or live GPS is used. Restarting restores the sample data.

---

## 🚀 Start it with ONE command

**On Windows (PowerShell — the usual terminal):**

```powershell
.\start.ps1
```

(or `bash start.sh` if you prefer the Git Bash version)

**On Linux / macOS / Git Bash:**

```bash
./start.sh
```

That's it. The script will:

1. Check that Flutter is installed (and use the bundled copy in `../.tooling` if you have it)
2. Download all the packages the app needs
3. Find your connected Android phone or emulator
4. Build and launch the app

**Prefer double-clicking?** Open the `raahsetu` folder in File Explorer and
double-click **`start.bat`** — it does the same thing.

### Other one-word commands

| Command | What it does |
|---|---|
| `.\start.ps1` (or `./start.sh`) | run the app on a phone/emulator (live reload while coding) |
| `.\start.ps1 apk` | build the installable APK file |
| `.\start.ps1 test` | run the Flutter test suite |

### Where is the APK?

After `./start.sh apk` (or `flutter build apk --debug`) the file is here:

```
build/app/outputs/flutter-apk/app-debug.apk
```

Copy that file to any Android phone (Android 5+) and tap it to install.

### First time only: 10-minute setup

If `./start.sh` says Flutter is missing, install these once:

1. **Flutter SDK** 3.50+ → <https://docs.flutter.dev/get-started/install>
2. **Android Studio** → <https://developer.android.com/studio>
   (during setup it installs the Android SDK for you)
3. Open a terminal and run `flutter doctor` — fix anything marked ✗
4. Accept the Android licences: `flutter doctor --android-licenses`

The full list of every package and version the app uses is in
**`requirements.txt`**.

### No phone? No problem.

- In Android Studio: **Device Manager → Create Device → pick a Pixel → run it**,
  then `./start.sh` again, **or**
- Just build the APK (`./start.sh apk`) and install it on any phone later.

---

## 📱 What you can try in the app (2-minute tour)

1. **Splash → Welcome** — pick **"I need to move goods"** → *Continue as Requester*
2. **Requester Home** — see the "Post a Freight Request" button, nearby
   transporters and Smart Load Pooling
3. **Post a Freight Request** — 4 easy steps: cargo → route → preferences →
   publish. Your request instantly appears for transporters.
4. Go to **Profile → Switch to porter mode** (no logout needed)
5. **Porter Dashboard** — see "Your Next Journey" and "AI Freight Opportunities"
6. **Find Loads** — your new request is there. Accept it.
7. **Journey Setup → Find Optimised Freight Route → Quantum Freight Optimiser**
   — watch the 7-stage "QCG-DPD" simulation and accept the route
8. **Route Control** — press a scenario like *Road blockage* and watch the app
   find a new route (or refuse one that's too slow)
9. **Return Loads** — press **Find Return Cargo** and attach a return load
10. **Earnings** — charts showing the (illustrative) money story

You can also open **My Requests → Track** to watch the simulated truck move,
and **Price breakdown** to see exactly how each rupee of the estimate is made.

---

## 🧰 What's inside (project map)

```
raahsetu/
├── start.sh / start.bat      ← the ONE-command launcher
├── requirements.txt          ← every tool + package version needed
├── pubspec.yaml              ← Flutter package list
├── android/                  ← Android build files (Gradle)
├── test/                     ← widget tests + screenshot helper
└── lib/                      ← ALL the app code (Dart)
    ├── main.dart             ← app entry point
    ├── app/                  ← theme, navigation, bottom bars
    ├── core/                 ← colours, spacing, formatters, demo geography
    ├── models/               ← data shapes (request, trip, porter, …)
    ├── data/
    │   ├── mock/             ← the sample Indian freight data
    │   └── repositories/     ← the in-memory "fake backend"
    ├── providers/            ← Riverpod state (shared by BOTH dashboards)
    ├── screens/
    │   ├── requester/        ← home, post request, my requests, tracking, price, profile
    │   ├── porter/           ← dashboard, journey setup, optimiser, route control,
    │   │                        return loads, trips, earnings, profile
    │   ├── shared/           ← notifications, edit profile
    │   ├── splash/  welcome/
    └── widgets/              ← reusable cards, charts and the custom map painter
```

**One data source, two dashboards:** both sides read the same repository, so
when a requester posts a load the porter sees it immediately, and when a porter
accepts a load (or a whole optimised route) the requester's status updates on
the spot.

---

## 🧪 Tests & quality checks

```bash
./start.sh test          # run the Flutter test suite
flutter analyze          # analyze Dart code
flutter test             # run all Flutter tests
```

The tests render **every screen at 360 px and 412 px width** with the real
font loaded, so any layout overflow fails the build instead of showing yellow
stripes on a small phone.

There is also a screenshot helper (already-generated pictures live in
`test/goldens/`):

```bash
flutter test test/golden_screens_test.dart --update-goldens   # regenerate PNGs
flutter test --dart-define=GOLDEN_COMPARE=true                # pixel-compare them
```

---

## 📦 Packages used (short list)

| Package | Why |
|---|---|
| `flutter_riverpod` | shared state between the two dashboards |
| `go_router` | all navigation + bottom navigation shells |
| `material_ui` | Material 3 components |
| `intl` | Indian number formatting (₹1,23,456) |

Full pinned list: **`requirements.txt`**.

---

## ⚠️ What is simulated (on purpose)

- **Distances, ETAs, prices, earnings** — calculated by simple local formulas,
  always labelled "illustrative" in the app
- **Live tracking** — a local timer moves a truck icon on a hand-drawn map
- **Quantum optimiser (QCG-DPD)** — a scripted 7-stage animation with fixed
  results; no quantum computer or solver is contacted
- **Road blockage / driver deviation** — scripted scenarios you trigger
- **Calls, SMS, payments, receipts** — demo dialogs only

Everything is structured so a real backend, real maps (e.g. Mappls SDK) and
real payments can be plugged in later **without rewriting the UI** — swap the
classes in `data/repositories/` and `data/mock/`.

---

## Full-Stack Development

RaahSetu includes a FastAPI + PostgreSQL backend in `backend/`. Core shipment,
vehicle, and trip actions use this API. Pricing, route optimization, location
search, tracking, pooling, return-load suggestions, and some profile fields are
not yet backed by live services and must not be treated as real transactions.

### Backend setup

**Windows (PowerShell):**

```powershell
cd backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env and set DATABASE_URL before continuing.
.\.venv\Scripts\python.exe manage_db.py
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload
```

**macOS/Linux/Git Bash:**

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
cp .env.example .env
# Edit .env and set DATABASE_URL before continuing.
python manage_db.py
python -m uvicorn app.main:app --reload
```

When `AUTH_DEV_MODE=true` is set, Supabase JWT verification is bypassed.
Pass a user ID via the `X-Dev-User-Id` header to authenticate without
Supabase. Use this only for local development.

### Frontend setup

```bash
# Install Flutter dependencies
flutter pub get

# Run on Android emulator (10.0.2.2 reaches host localhost)
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000

# Run on web or desktop
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

`start.ps1`, `start.sh`, and `start.bat` accept `RAAHSETU_API_BASE_URL`, `SUPABASE_URL`, and
`SUPABASE_ANON_KEY` environment variables and forward them to Flutter. They
also read the two Supabase client values from `backend/.env` when present.
Plain `flutter run` does not read `.env`; pass values with `--dart-define` if
you run Flutter directly. The anon/publishable key is required for live
sign-in and sign-up. Never use the service-role or JWT signing key in the app.
On a physical phone, set the API URL to the computer's reachable LAN address (for
example `http://192.168.1.20:8000`). `10.0.2.2` only works in the Android
emulator. Use HTTPS for production.

### Without the backend

Some app areas still need production services. Until those are connected, use
the core shipment, vehicle, and trip screens only; other estimates and
suggestions are not live data.
