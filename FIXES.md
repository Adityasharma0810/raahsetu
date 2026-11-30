# Fixes report

## Publish request bug

**Root cause:** the Requester form defaults to `Urgency.standard`, and
`FreightNotifier.postRequest` sent `draft.urgency.name` (`"standard"`, or
`"priority"`/`"critical"`) verbatim as `urgency`. The committed backend passed
that value straight into `Shipment.urgency`, but the database has
`CHECK (urgency = ANY (ARRAY['normal', 'urgent']))`. The insert therefore failed
at commit with an `IntegrityError`, which FastAPI returned as a bare
**500 Internal Server Error** with no usable `detail`. The screen then printed
the raw exception text: `Could not publish shipment: ...`.

**Reproduction (no secrets printed):** the exact app payload was sent to
`POST /api/shipments` through `TestClient` with request logging, with the
committed pass-through behavior restored (no urgency normalization), and with a
real `shipper` profile that does have its `ShipperProfile` row. Result:
`INFO httpx HTTP Request: POST http://testserver/api/shipments "HTTP/1.1 500 Internal Server Error"`;
response body: `Internal Server Error`. The same payload returns `201 Created`
once the UI value is mapped to `normal` (or the backend normalizes the alias),
which confirms the contract mismatch rather than auth or dates.

| Suspect | Real? | Evidence |
|---|---|---|
| a) Role / missing `ShipperProfile` | No, for this failure | `POST /api/profiles` creates `ShipperProfile` for `role=shipper`; the live DB has 1 shipper, 1 shipper profile, and 0 shippers without one. The endpoint's 403 path is still kept and given a clear message for legacy profiles. |
| b) Timezone / date order | Contributing edge case, not this failure | Both pickers produce naive local `DateTime`s, so comparison is consistent. The UI allowed `deadline == pickup`, while the backend requires `deadline > pickup`; now rejected in the UI and provider. |
| c) Urgency / weight / units | **Yes — root cause** | `standard` is not valid in the DB; `quantity_kg` comes from the untyped weight field, so `<= 0` produced another unhelpful 500. Both are now normalized/validated. |
| d) Missing/expired token, silent 401 sign-out | Not the cause here, but real UX bug | `ApiClient` called `on401`, which signed out with no explanation. A 401 now produces an explicit "session expired, sign in again" message. |
| e) Exception swallowed / vague message | Yes | Repository threw `Exception('Failed to create shipment: $status $body')`; the screen showed it raw. Errors are now typed and mapped to plain language from the backend's `detail`. |

## Baseline vs final

| Check | Baseline (Phase 0) | Final |
|---|---:|---:|
| `flutter analyze --no-pub` | 22 info, 0 errors, 0 warnings | **0 issues** (0 info, 0 errors, 0 warnings) |
| `flutter test` | 68 passed, 1 skipped | **74 passed, 0 skipped** |
| `python -m pytest backend/tests -v` | 5 passed, 1 deprecation warning | **107 passed, 1 deprecation warning** |

The remaining backend warning is dependency-level:
`StarletteDeprecationWarning: Using httpx with starlette.testclient is deprecated; install httpx2 instead.`
It was present at baseline and is not caused by application code.

## Baseline lint breakdown

| Rule | Count at baseline | Final |
|---|---:|---:|
| `use_null_aware_elements` | 13 | 0 |
| `deprecated_member_use` | 5 | 0 |
| `unintended_html_in_doc_comment` | 1 | 0 |
| `prefer_final_fields` | 1 | 0 |
| `use_build_context_synchronously` | 1 | 0 |
| `unnecessary_string_interpolations` | 1 | 0 |

Baseline artifacts: `BASELINE.md`, `analyze_baseline.txt`, `test_baseline.txt`,
`pub_get_baseline.txt`, `backend/pytest_baseline.txt`.

## Phase commits

| Phase | Commit | Summary |
|---|---|---|
| 0 | `6ea4d28` | Recorded measured baseline before any code changes. |
| 1 | `561572c` | Replaced the skipped flow test with an API-backed provider test; no tests deleted or skipped. |
| 2 | `da0372e` | Fixed deprecated APIs, mounted guards, typed stubs and async/await correctness lints. |
| 3 | `134b0da` | Added shared refresh queue, notify failure surfacing, mutation guards, explicit unsupported-feature failures, local notification read state, real trip-stop assertions, backend status filtering, typed catches, and requester cancel wiring. |
| 4 | `2814a77` | Added route auth/error tests (401/403/404/409/422), row locks for status transitions, commit rollback, booking uniqueness, configurable CORS, and production startup safety. |
| 5 | `122d9d6` | Untracked 2,921 vendored `.venv` files, sanitized `.env.example`, expanded ignores, and corrected READMEs/launchers for API-backed setup. |
| 6 | `78a3621` | Applied 15 safe `dart fix` suggestions and cleared the final doc-comment info. |

Verification artifacts: `analyze_phase3.txt`–`analyze_phase6.txt`,
`test_phase3.txt`–`test_phase6.txt`, `backend/pytest_phase3.txt`,
`backend/pytest_phase4.txt`, `dart_fix_dry_run.txt`, `dart_fix_apply.txt`.

## Functional fixes

- `FreightNotifier.refresh()` now shares one in-flight load; concurrent callers
  wait instead of being dropped, and failures are stored as `AsyncError` with a
  stack trace and rethrown to mutation callers.
- All API mutations wait for an in-flight load and refuse to run on a failed
  state, preventing false success banners on stale state.
- `assignPorter`, trip re-optimisation, pooling, return-load attachment and live
  route changes now throw `UnsupportedError` when the backend has no endpoint.
- Notification read state is updated locally through `AppNotification.copyWith`.
- Both porter-assignment call sites await the call and show an error snackbar on
  failure.
- Untyped `catch (_)` blocks in app startup, auth providers and routing now use
  typed `Error`/`AuthException` handlers.
- Backend list-trip endpoints honor `?status=...`; trip responses use real stop
  locations from `trip_stops`; `TripModel` requires `vehicle_id`.
- Backend status transitions lock the affected row, roll back failed commits,
  avoid resurrecting cancelled shipments, and enforce one booking per
  trip/shipper.
- CORS origins are configurable with a localhost-only development default and
  no cross-origin access by default in production. Startup fails when
  `AUTH_DEV_MODE=true` with `APP_ENV=production`.

## Manual device checks

`flutter devices` found only macOS and Chrome; no Android device or emulator
was connected, so no on-device manual UI run was possible in this environment.

Recommended manual checks:

1. Start the backend with a reachable `DATABASE_URL` and run `python manage_db.py`.
2. Emulator/web: `RAAHSETU_API_BASE_URL=http://10.0.2.2:8000 ./start.sh`
   (or `http://localhost:8000` for `flutter run -d chrome`). Physical phone:
   use the computer's LAN IP and confirm CORS allows the web origin if testing web.
3. Live Supabase: confirm sign-up/sign-in with `SUPABASE_URL` and
   `SUPABASE_ANON_KEY`. Local dev: confirm `AUTH_DEV_MODE=true` plus
   `X-Dev-User-Id` reaches `/api/profiles/me`.
4. Requester: publish a request, verify it appears in porter Find Loads, cancel
   it from My Requests, and verify the API shows `cancelled`.
5. Porter: claim a shipment with an owned vehicle, then accept → start →
   complete the trip; verify status history and vehicle availability.
6. Open unsupported actions (direct porter assignment, pooling, return cargo,
   re-optimisation) and verify an error is shown instead of a success message.
7. Mark notifications read and confirm the unread count drops after refresh
   (state is local-only).

## Intentional leftovers

- The historical Git objects still contain the old `backend/.env` and the
  old credential-looking `.env.example` value. The working tree is sanitized and
  current files are ignored/untracked; history was not rewritten.
- `backend/.venv` was untracked but left on disk; `backend/.venv_macos` and
  `.pytest_cache/` are ignored. No vendored dependency is in Git anymore.
- Backend route tests use a fake session because the models use PostgreSQL
  `PGEnum`/UUID types that do not run on SQLite. Real database integration
  testing is still a separate task.
- Pricing, ETA, tracking animation, road-deviation scenarios, the quantum
  optimiser animation and notification read state remain local/illustrative
  until real endpoints exist.
- Golden image comparison remains opt-in with `--dart-define=GOLDEN_COMPARE=true`;
  ordinary `flutter test` intentionally does not pixel-compare them.
