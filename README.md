# RaahSetu

RaahSetu is an Android-first freight app for farmers, businesses, and vehicle owners. Senders post shipments with pickup windows and delivery deadlines. Drivers register vehicles, find loads, plan shared trips, and update delivery progress from the same app.

| Role | What you can do |
| --- | --- |
| **Sender** (Requester) | Create, edit, and cancel shipments, review bookings, and follow trip status. |
| **Driver** (Porter) | Manage vehicles, browse and claim eligible loads, review optimized trip proposals, find return cargo, and start or complete trips. |

Flutter uses Riverpod for app state and Supabase Auth for sign-in. The FastAPI backend verifies Supabase tokens and stores profiles, vehicles, shipments, bookings, trips, and optimization results in PostgreSQL. The app interface supports English, Hindi, and Kannada.

[Local setup](#local-setup) · [Route optimization](#route-optimization) · [Saathi assistant](#saathi-assistant) · [Tests](#tests) · [Troubleshooting](#troubleshooting)

## Local setup

You’ll need Flutter with Dart **3.14 or later in the 3.x series**, JDK **17**, the Android SDK and platform tools, and an Android emulator or a phone with USB debugging enabled. The backend setup below uses Python **3.12** and a Supabase project with a reachable PostgreSQL database. Check your Android tooling with the commands below.

~~~bash
flutter doctor -v
flutter doctor --android-licenses
~~~

### 1. Configure the backend

From the repository root, create a virtual environment and install the Python dependencies. Copy the example environment file on first setup. Reuse your existing `.env` on subsequent runs.

**Windows PowerShell**

~~~powershell
Set-Location backend
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
~~~

**macOS or Linux**

~~~bash
cd backend
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
cp .env.example .env
~~~

Set the following values in `backend/.env`.

| Setting | Value |
| --- | --- |
| `DATABASE_URL` | Your PostgreSQL connection string. Use the `postgresql+psycopg://` scheme with the host, port, and username shown by Supabase Connect. |
| `SUPABASE_URL` | The Supabase project URL. Use the same project in the Flutter configuration. |
| `AUTH_DEV_MODE` | Keep `false` for normal app sign-in. |

See the [backend environment template](backend/.env.example) for optional JWT, CORS, and assistant settings. Keep database credentials and signing secrets in the backend environment.

### 2. Initialize the schema and start the API

Run these commands from `backend/`. Run `manage_db.py` when setting up a fresh database or installing the SuperFlow callbacks. For a database with existing data, review the script and back up the database before updating its schema.

**Windows PowerShell**

~~~powershell
.\.venv\Scripts\python.exe manage_db.py
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
~~~

**macOS or Linux**

~~~bash
.venv/bin/python manage_db.py
.venv/bin/python -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
~~~

| Local endpoint | Purpose |
| --- | --- |
| [/health](http://localhost:8000/health) | Checks that the API is responding. |
| [/health/db](http://localhost:8000/health/db) | Checks that the backend can connect to PostgreSQL. Look for `"database":"connected"`. |
| [/docs](http://localhost:8000/docs) | Opens the interactive OpenAPI documentation. |

### 3. Configure and launch Flutter

In a second terminal at the repository root, copy [`env.example.json`](env.example.json) to `env.json` using `Copy-Item env.example.json env.json` on PowerShell or `cp env.example.json env.json` on macOS or Linux.

| Key | Value |
| --- | --- |
| `SUPABASE_URL` | The same Supabase project URL as `backend/.env`. |
| `SUPABASE_ANON_KEY` | The project’s publishable or legacy anon key. |
| `API_BASE_URL` | The backend address the device can reach. See the options below. |

| Android setup | `API_BASE_URL` | Connection |
| --- | --- | --- |
| Emulator or USB phone with ADB forwarding | `http://localhost:8000` | Run `adb reverse tcp:8000 tcp:8000`. If multiple devices are connected, add `-s DEVICE_SERIAL` after `adb`. |
| Android Studio emulator using the host alias | `http://10.0.2.2:8000` | The emulator sends requests to the host’s loopback interface. |
| Phone on the same Wi-Fi network | `http://YOUR_COMPUTER_LAN_IP:8000` | Start Uvicorn with `--host 0.0.0.0` and allow port 8000 on your development network. |

The build embeds these values in the app. Use the publishable or anon key in `env.json` and keep service-role keys, database credentials, JWT secrets, and Lyzr credentials in `backend/.env`. Rebuild after changing `env.json`.

| Task | PowerShell | macOS or Linux |
| --- | --- | --- |
| Run the app | `.\start.ps1` | `bash ./start.sh` |
| Build a debug APK | `.\start.ps1 apk` | `bash ./start.sh apk` |
| Run Flutter tests | `.\start.ps1 test` | `bash ./start.sh test` |

Windows Command Prompt users can run `start.bat` with the same arguments. The launchers run `flutter pub get` and pass `--dart-define-from-file=env.json` when building or running the app. You can also run Flutter directly.

~~~bash
flutter pub get
flutter run --dart-define-from-file=env.json
~~~

The debug APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. Install it on the connected device with `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.

## Route optimization

The driver’s **Route Optimizer** runs a quantum-inspired simulated annealing engine in the backend. It groups compatible pending shipments onto available vehicles, applies capacity and time-window constraints, and schedules each pickup before its delivery. It can also reoptimize affected proposals and find return cargo for eligible trips.

Running the optimizer creates trip proposals for the driver to review and accept or reject. Each proposal includes the vehicle, load, stop sequence, and estimated cost. The engine allocates estimated trip cost in proportion to each shipment’s weight multiplied by the distance it rides on the trip. The rounded allocations add up to the trip total.

- `POST /api/optimization/preview` evaluates selected shipment and vehicle IDs without saving proposals.
- `POST /api/optimization/runs` runs the optimizer and stores proposals. You can supply shipment and vehicle IDs to limit the run.
- `GET /api/optimization/proposals/{trip_id}` returns the stop sequence and estimated cost allocations.

See the [Flutter integration guide](backend/docs/optimization/PHASE11_FLUTTER_INTEGRATION.md) and the [cost allocator](backend/app/optimization/cost_allocator.py) for details.

## Saathi assistant

Saathi accepts typed and spoken requests from signed-in users. It can answer questions about accessible records, open relevant screens, and fill supported shipment form fields. Android speech recognition and text-to-speech use the selected language and the device’s installed language support.

The `voice-tool-call` SuperFlow routes requests by account role.

| Role | Supported actions |
| --- | --- |
| Sender | Create and cancel shipments. |
| Driver | Register vehicles, claim loads, run route optimization, and start or complete trips. |

Named HTTP Request nodes send action arguments to role-scoped Supabase callbacks with a short-lived ticket. The backend checks the callback and account permissions before showing a confirmation. The user can confirm in the app or say the confirmation word in the selected language.

For a deployment that uses the saved SuperFlow, configure the following settings in `backend/.env`.

~~~dotenv
ASSISTANT_ENABLED=true
ASSISTANT_WRITES_ENABLED=true
LYZR_API_KEY=<workspace-api-key>
LYZR_REQUESTER_AGENT_ID=<sender-agent-id>
LYZR_PORTER_AGENT_ID=<driver-agent-id>
LYZR_SUPERFLOW_ID=<deployed-workflow-id>
LYZR_SUPERFLOW_TOOLS_ENABLED=true
~~~

Run `manage_db.py` against the Supabase database used by the workflow, then restart the API. The app shows Saathi when the signed-in `GET /api/assistant/health` reports `enabled: true`. Set `ASSISTANT_WRITES_ENABLED=false` for read-only assistance.

See the [Saathi setup guide](docs/lyzr/README.md) for the workflow, callbacks, and direct-agent configuration.

## Demo features

Live GPS movement and road deviations are simulated. The app’s standalone price and earnings screens show illustrative estimates. Calls, SMS, payments, and receipts are demo interactions. Notification read state is stored on the device.

## Project layout

| Path | Contents |
| --- | --- |
| [`lib/`](lib/) | Flutter screens, Riverpod providers, API repositories, localization, and the Saathi interface. |
| [`backend/app/api/routes/`](backend/app/api/routes/) | FastAPI routes for profiles, shipments, vehicles, bookings, trips, optimization, and the assistant. |
| [`backend/app/optimization/`](backend/app/optimization/) | Assignment, route planning, constraints, cost allocation, and return-load logic. |
| [`backend/app/assistant/`](backend/app/assistant/) and [`backend/migrations/`](backend/migrations/) | Lyzr integration, action validation, and the Supabase callback migration. |
| [`test/`](test/) and [`backend/tests/`](backend/tests/) | Flutter and Python tests. |
| [`docs/lyzr/`](docs/lyzr/) and [`backend/docs/optimization/`](backend/docs/optimization/) | Assistant and optimization references. |

## Tests

Run these checks from the repository root.

~~~bash
flutter pub get
flutter analyze
flutter test
~~~

Golden-image comparison is opt-in with `flutter test --dart-define=GOLDEN_COMPARE=true`.

From `backend/`, run `.\.venv\Scripts\python.exe -m pytest -q` on Windows or `.venv/bin/python -m pytest -q` on macOS or Linux. The backend route tests mock database sessions. A syntactically valid `DATABASE_URL` is required at import time.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| The app reports **Connection refused** | Open `/health` on the host, check the device’s `API_BASE_URL`, and verify ADB forwarding with `adb reverse --list` if the app uses `localhost`. |
| `/health/db` returns 503 | Check the connection string, credentials, and network access to the configured PostgreSQL endpoint. |
| Sign-in works but the app reports **No profile created** | Complete sender or driver onboarding. If saving the profile fails, check the backend and database health and inspect the response to `POST /api/profiles`. |
| The API returns 401 after sign-in | Check that both configurations point to the same Supabase project, then sign in again to refresh the token. |
| The app reports **Supabase not configured** | Fill in `env.json`, rebuild with `--dart-define-from-file=env.json`, and reinstall if using an APK. |
| Sign-in and sign-up cannot reach Supabase in the Android emulator | Check whether the emulator resolves the hostname from `SUPABASE_URL` with `adb shell ping -c 1 <hostname>`. If name resolution works on the host and fails in the emulator, stop the AVD and cold boot it with `emulator -avd <AVD_NAME> -no-snapshot-load -dns-server 8.8.8.8,8.8.4.4` from the Android SDK's `emulator` directory. Replace the DNS addresses if your network requires its own resolvers. |
| Kotlin reports **Could not close incremental caches** on Windows | Stop the Gradle daemons from `android/` with `.\gradlew.bat --stop`, then run `flutter clean` and `flutter pub get` from the repository root before rebuilding. The project disables Kotlin incremental compilation for cross-drive plugin paths. |
| Saathi is missing or cannot prepare an action | Check the signed-in assistant health endpoint, the agent IDs, the live workflow version, and whether the callback migration is installed. |
