# RaahSetu Backend (FastAPI)

FastAPI backend for the Rural Freight Aggregation & Optimization Platform.

## Prerequisites
- Python 3.11+ (recommended)
- A reachable PostgreSQL database (e.g., Supabase) and a valid `DATABASE_URL`

## Project structure (backend)
```
backend/
  app/
    main.py
    core/
      config.py
    db/
      database.py
    api/
      routes/         # health, profiles, vehicles, shipments, trips, bookings
  tests/              # auth, route error and status-transition tests
  .env.example
  requirements.txt
  README.md
```

## Setup
From the `backend/` directory:

```bash
cd backend
python -m venv .venv
```

Activate the virtual environment:
- Windows (PowerShell):
  ```bash
  .venv\Scripts\Activate.ps1
  ```
- Windows (CMD):
  ```bash
  .venv\Scripts\activate.bat
  ```
- macOS/Linux:
  ```bash
  source .venv/bin/activate
  ```

Install dependencies:
```bash
pip install -r requirements.txt
```

## Environment variables
1. Copy `.env.example` to `.env`:
   ```bash
   cp .env.example .env
   ```
   (On Windows PowerShell you can also use: `Copy-Item .env.example .env`)
2. Edit `.env` and set `DATABASE_URL`.

Example format (Supabase pooler example):
```
DATABASE_URL=postgresql+psycopg://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:6543/postgres
```

Notes:
- Do not commit `.env`.
- Keep credentials only in your local `.env` file.
- `.env.example` documents all supported settings, including Supabase JWT
  verification, `AUTH_DEV_MODE`, and `CORS_ALLOWED_ORIGINS`.
- `SUPABASE_URL` in the backend **must be the same Supabase project** as the
  app's `SUPABASE_URL` in `env.json`. A different project makes every
  authenticated request return 401 because the JWT issuer/audience will not
  match.
- On startup the server logs whether auth is configured (dev mode, Supabase JWT,
  or not configured). No secrets are logged.
- `AUTH_DEV_MODE=true` allows the `X-Dev-User-Id` header to bypass JWT
  verification. Keep it false in production; startup fails when
  `APP_ENV=production` and `AUTH_DEV_MODE=true`.
- With no `CORS_ALLOWED_ORIGINS`, localhost is allowed in development and no
  cross-origin requests are allowed in production. Set a comma-separated list
  (or JSON array) of browser origins for deployed web clients.

## Run the tests

```bash
python -m pytest tests -v
```

Route tests use a fake session; they do not require a live database.

## Return journey schema

Before deploying the return-journey optimization endpoints, apply
[`migrations/add_return_leg_markers.sql`](migrations/add_return_leg_markers.sql)
to the existing Supabase database. It adds leg markers to `trip_orders` and
`trip_stops`; `manage_db.py` does not apply migrations to an existing database.

## Run the server
From the `backend/` directory (with venv activated):

```bash
# Create missing schema objects in an empty PostgreSQL database.
# Back up existing installations; this is not a schema migration tool.
python manage_db.py

uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

The API will be available at:
- http://localhost:8000/
- Swagger UI: http://localhost:8000/docs

## Test endpoints
### 1) GET /health
Checks that the API process is running.

Example (PowerShell):
```bash
curl http://localhost:8000/health
```

Expected response:
```json
{"status":"ok"}
```

### 2) GET /health/db
Runs a simple query (`SELECT 1`) against the database using `DATABASE_URL`.

Example (PowerShell):
```bash
curl http://localhost:8000/health/db
```

Possible responses:
- Success (DB reachable):
  ```json
  {"status":"ok","database":"connected"}
  ```
- Failure (DB not reachable / bad credentials / network issue):
  - HTTP `503` with a JSON detail like:
    ```json
    {
      "detail": {
        "status": "error",
        "database": "disconnected",
        "message": "Database connection test failed."
      }
    }
    ```

Important: only treat the database as connected if `/health/db` returns HTTP 200 with `"database":"connected"`.
