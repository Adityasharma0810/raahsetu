# Phase 11 — Flutter Frontend Integration (QISA Optimization Engine)

Status: **COMPLETE**. All verification commands were actually executed; results
reported verbatim below.

---

## 1. Audit findings (what was real vs. incomplete before Phase 11)

### Already fully API-backed (untouched, still working)
- **Auth**: Supabase auth (`lib/providers/auth_provider.dart`), role-based
  routing/shells (`lib/app/router.dart`, `lib/app/shells.dart`).
- **FreightNotifier** (`lib/providers/freight_provider.dart`) — explicitly
  "No mock repositories are used": shipments, vehicles, trips, bookings all go
  through the FastAPI repositories in `lib/data/repositories/`.
- Trip lifecycle ops `acceptTrip`, `rejectTrip`, `startTrip`, `completeTrip`,
  `createBooking`, `cancelBooking`.
- Farmer shipment status rendering already mapped
  pending/proposed/booked/in_transit/delivered.
- `TripModel.fromJson` already parsed `trip_stops` raw maps and orders, so
  optimized stop sequences were contract-safe.

### Disconnected pieces (all fixed in Phase 11)
| Location | Before | After |
|---|---|---|
| Optimization trigger | No `POST /api/optimization/runs` anywhere | `runOptimization()` in FreightNotifier; trigger + results UI in OptimiserScreen |
| `OptimiserScreen` | 35-line placeholder ("not connected") | Full screen: run button, run summary, proposal cards with stops/route/allocations/utilization, unassigned reasons, loading/error/empty states, accept/reject |
| `acceptOptimisedRoute()` | `UnsupportedError` | `acceptProposal`/`rejectProposal` on the real Phase 9 endpoints |
| `acceptReturnLoad(ReturnLoad)` | `UnsupportedError` | `acceptReturnLoad(tripId, shipmentId)` on `PATCH /api/optimization/return-loads/{trip}/{shipment}/accept` |
| Return-loads screen | Demo-only providers returning `[]`, "not connected" snackbar | "Find Return Cargo" scans the real endpoint; acceptance is explicit and revalidated server-side |
| Shipment cancellation | No engine notification | `cancelShipment` now also calls `POST /api/optimization/reoptimize` (best-effort; cancellation already succeeded) |
| Route map | `RouteMap` widget existed but decorative | Reused with **real stop coordinates** from proposal detail, labeled "indicative map, not turn-by-turn navigation" |

### Audit items deliberately left as-is
- `selfHealTrip`, `joinPool`, `confirmReroute`, `assignPorter` still throw
  `UnsupportedError` — no matching backend endpoints exist; faking them is
  forbidden by the project rules.
- Notification read-state remains local-only (no backend endpoint).
- `demoPorterProvider` placeholder values remain only in demo-only screens
  (`journeyPlanProvider` is not persisted anywhere — unchanged scope).
- No map/routing provider dependency exists (no flutter_map/google_maps in
  pubspec). Per requirements, the engine-estimated route is shown on the
  existing illustrative `RouteMap` with an explicit disclaimer rather than
  fabricating a "real" map claim.

## 2. Files created / modified (Flutter side)

**Created**
- `lib/data/repositories/optimization_api_repository.dart` — DTOs + repository
  for all 9 Phase 9 optimization endpoints. Pure transport layer; **no
  optimization logic in Flutter**.
- `test/optimization_api_repository_test.dart` — parses REAL response payloads
  captured from the live backend (see §4).
- `test/fixtures/optimization_fixtures.json` — real captured JSON shapes.
- `env.json` (gitignored) — from `env.example.json` + backend `.env` values
  (URL only; no service-role key ever copied).
- `web/` — Flutter web platform folder (via `flutter create . --platforms web`),
  required to run on Chrome.
- `backend/benchmarks/e2e_flutter_scenario.py` — live-DB E2E for this phase.

**Modified**
- `lib/providers/freight_provider.dart` — added optimization repo + methods
  (`runOptimization`, `getProposalDetail`, `acceptProposal`, `rejectProposal`,
  `reoptimize`, `loadReturnLoads`, `acceptReturnLoad`, `dismissReturnLoad`);
  removed the two `UnsupportedError` stubs those replace; `cancelShipment`
  triggers reoptimize best-effort.
- `lib/providers/porter_provider.dart` — `returnLoadsProvider` /
  `acceptedReturnLoadsProvider` became stateful providers fed by the real
  endpoint; added `returnLoadFromApi` mapper.
- `lib/screens/porter/optimiser_screen.dart` — rebuilt (see above).
- `lib/screens/porter/return_loads_screen.dart` — real scan + explicit accept.
- `lib/models/return_load_model.dart` — additive optional `tripId` field.

**Backend (bug fixes found by the live E2E — see §4)**
- `backend/app/optimization/service.py`:
  1. `reoptimize` now dissolves every proposed trip whose members the engine
     re-planned (not only `affected_trips`), releases their shipments to
     pending, and `re-proposes` them from persistence — previously a shipped
     member of an unchanged re-planned trip crashed persistence.
  2. `_persist_revised_proposals` calls `db.flush()` first: the session runs
     with `autoflush=False`, so the pending-shipments re-query could not see
     status transitions made earlier in the same transaction.

## 3. Workflows now end-to-end

- **Farmer**: register/login → create shipment (pickup/delivery, cargo,
  window, deadline) → submit → track status (pending → proposed → booked →
  in_transit → delivered) → cancel (now triggers engine re-optimization).
- **Transporter**: register/login → register vehicles → set availability →
  Route planning screen → Run optimization → view proposals (vehicle,
  shipments, km, duration, cost, utilization %, pickup/delivery sequence,
  per-shipment cost allocation) → Accept / Reject (reject releases shipments
  and triggers backend replacement search) → active trips (existing screens) →
  Return loads (scan → explicit accept).
- **No auto-confirmation anywhere**: proposals persist as `proposed`;
  acceptance is an explicit transporter action revalidated server-side;
  return loads require explicit acceptance.

## 4. Verification results (real commands, real outputs)

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze --no-pub` | **No issues found!** |
| Full Flutter suite | `flutter test` | **127 passed** (122 pre-existing + 5 new) |
| New DTO tests | `flutter test test/optimization_api_repository_test.dart` | **+5: All tests passed!** (parses live-captured payloads) |
| Backend suite | `python -m pytest tests/ -q` | **560 passed, 3 skipped** (unchanged) |
| Live E2E | `python -m benchmarks.e2e_flutter_scenario` | **ALL CHECKS PASSED (real database)** — details below |
| Chrome boot | `flutter run -d chrome --dart-define-from-file=env.json --web-port 8765` | Compiled; debug service connected; `main` started; config gate logged `SUPABASE_ANON_KEY set=false` (expected — no anon key on this machine) |

### Live E2E scenario details (real Supabase PostgreSQL)
Safety contract identical to Phase 10: baseline counts + statuses recorded,
`PHASE11-E2E`-marked test data only, exact restoration verified
(`cleanup counts equal: True | shipment status drift: []`).

Scenario: 3 shipments (diverse weights/deadlines) + 2 vehicles (truck 2000 kg,
tempo 800 kg) → QISA run → capacity respected (1300 ≤ 2000 kg) → all 3
delivery deadlines met → stop sequence [1..6] contiguous → allocations
estimated-only, sum = trip cost (₹3513.89) → accept proposal (revalidated) →
force second proposal + **reject** → shipments released (pending/re-proposed)
→ cancel a shipment → reoptimize `completed`, proposed trip dissolved,
**accepted trip untouched** → return-load proposals listed (proposals only).
Real response payloads captured to `test/fixtures/optimization_fixtures.json`.

### Bugs found and fixed by this E2E (not caught by the 560 fake-session tests)
1. Rejection → replacement-proposal shipments stayed `proposed` on the
   replacement trip; a later reoptimize that re-planned them crashed
   persistence (`Shipment … changed state during re-optimization`).
2. Same-class crash for members of unchanged re-planned trips
   (`autoflush=False` stale re-query).
Both fixed in `service.py`; full backend suite re-run green afterwards.

## 5. Remaining limitations (honest list)

1. **Interactive click-through in Chrome was not possible from this agent** —
   the app boots (verified) and every API call the screens make is covered by
   the live E2E + DTO tests, but human-style UI walkthrough (typing, tapping)
   requires a manual session. Also blocked: no Supabase anon key and no test
   account credentials exist on this machine, so real login through the UI
   could not be exercised.
2. **`flutter build web` (release) is blocked by the Windows Application
   Control policy** (`font-subset.exe` blocked — same policy that blocks the
   Hypothesis DLL). Debug-mode Chrome run works. On an unrestricted machine,
   release builds should work unchanged.
3. No real map/routing provider is configured; route visualization reuses the
   existing illustrative `RouteMap` with real coordinates and an explicit
   "not navigation" label. Adding flutter_map + OSRM later is a drop-in.
4. `selfHealTrip`/`joinPool`/`confirmReroute`/`assignPorter` remain explicit
   `UnsupportedError` stubs (no backend endpoints).
5. Return-load proposals are computed on demand, not persisted as first-class
   rows (deliberate decision from Phase 7; acceptance works against live
   shipments via the Phase 9 endpoint).
6. `journeyPlanProvider` local persistence and the demo porter model are
   unchanged (out of Phase 11 scope; no backend table exists for them).
