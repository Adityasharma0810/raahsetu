# Phase 0 — Repository Audit & Optimization-Engine Integration Plan

Status: audit complete. Phase 1 has NOT started. This document is the review artifact.

## 1. Existing backend architecture summary

Verified facts (all read from source; baseline test run executed):

- **App**: FastAPI, factory pattern in `backend/app/main.py` (`create_app()`), CORS with
  production guardrails, lifespan settings validation. Routers registered: `health`,
  `profiles`, `vehicles`, `shipments`, `trips`, `bookings`, `assistant`, and
  `agent_tools` (hidden from OpenAPI; Lyzr tool gateway with `X-Agent-Key`).
- **Auth** (`app/api/deps.py`): Supabase JWT via JWKS (ES256), optional legacy HS256,
  dev fallback `X-Dev-User-Id` (off by default, forbidden in production).
  Dependencies: `get_current_user_id`, `get_current_profile`, `require_roles(*roles)`.
- **DB** (`app/db/database.py`): SQLAlchemy 2.0 declarative, psycopg (v3) against
  Supabase PostgreSQL. `get_db()` session dependency. Models use `PGEnum(..., create_type=False)`
  — enum types already exist in Supabase.
- **Config** (`app/core/config.py`): pydantic-settings, `.env`, `extra="ignore"`.
- **Tests** (`backend/tests/`): 186 tests, all passing (verified: `python -m pytest tests/ -q`
  → `186 passed`). They use `MagicMock`/`FakeSession` in-memory fakes — **no real DB and
  no SQLite** (models are Postgres-specific). `conftest.py` overrides `get_db` globally.
- **Live DB reachability**: `inspect_schema.py` could **not** connect from this
  environment (connection error), so the live Supabase schema could not be dumped.
  Schema knowledge below comes from the ORM models, which are kept in sync with the
  database and contain explicit notes (e.g. the `one_active_trip_per_shipment`
  partial unique index on `trip_orders`).

### Status vocabularies actually in use (`app/models/enums.py`)

| Enum | Values |
|---|---|
| `ShipmentStatus` | pending, proposed, booked, in_transit, delivered, cancelled |
| `VehicleStatus` | available, unavailable, on_trip, maintenance |
| `TripStatus` | proposed, accepted, in_transit, completed, cancelled, rejected |
| `AssignmentStatus` | proposed, accepted, in_transit, completed, released, cancelled |
| `BookingStatus` | pending, accepted, rejected, cancelled, completed |
| `StopType` | pickup, delivery |

### Key business rules already enforced in routes

- `POST /api/trips` (`trips.py`): transporter-only; `SELECT … FOR UPDATE` on vehicle and
  shipments; vehicle must be `available` and owned by caller; all shipments must be
  `pending`; rejects if any shipment already has an active trip_order
  (proposed/accepted/in_transit); duplicate shipment IDs rejected; **capacity check**
  (`sum(quantity_kg) <= vehicle.capacity_kg`); `IntegrityError` → 409 (concurrency);
  writes `TripOrder`s + `TripStop`s (pickup then delivery per shipment) and flips
  shipments to `proposed`.
- Trip lifecycle `accept/reject/cancel/start/complete` with `TripStatusHistory` rows;
  reject/cancel release orders and reset shipments to `pending`; start/complete toggle
  vehicle `on_trip`/`available`.
- `POST /api/bookings`: shipper must have a shipment in the trip; unique
  `(trip_id, shipper_id)`; transporter `accept/reject` of pending bookings; cancel writes
  a `CancellationRecord`.
- `DELETE /api/shipments/{id}` blocked when `booked`/`in_transit`; `cancel` writes
  `CancellationRecord` and is blocked when an active trip assignment exists.
- Shipment `urgency` normalization aliases: standard→normal, priority/critical→urgent
  (DB constraint accepts only `normal`/`urgent`).
- `app/schemas/common.py`: `DecimalNumber` = Decimal serialized as JSON float. Reuse this
  for all engine money/quantity outputs.
- `app/assistant/pricing.py`: illustrative price estimate (distance table + breakdown).
  Estimate only; the engine must NOT reuse it as a binding price, but its
  "always label as estimate" convention should be followed.

## 2. Database/schema compatibility report

Tables (from ORM models, all already created in Supabase): `profiles`,
`shipper_profiles`, `transporter_profiles`, `vehicles`, `shipments`,
`optimization_runs`, `trips`, `trip_orders`, `trip_stops`, `bookings`,
`cost_allocations`, `cancellation_records`, `trip_status_history`.

| Engine need | Existing field | Verdict |
|---|---|---|
| Optimization run record | `optimization_runs` (algorithm_name, algorithm_version, status, input_snapshot JSONB, output_snapshot JSONB, objective_score, execution_time_ms, requested_by, error_message, created_at, completed_at) | **Fully usable.** Seed + config + version go inside `input_snapshot` JSONB — no migration needed. |
| Trip proposal persistence | `trips` (vehicle_id, optimization_run_id FK, total_distance_km, estimated_duration_hours, estimated_total_cost, actual_total_cost, total_cargo_kg) | **Fully usable.** |
| Shipment↔trip assignment | `trip_orders` (+ DB partial unique index preventing two active assignments per shipment) | **Usable**; gives DB-level protection against double assignment. |
| Pickup/delivery sequence | `trip_stops` (stop_type, stop_sequence, lat/lon, planned_arrival) | **Usable.** Existing `create_trip` writes a naive interleave (P1,D1,P2,D2…); the engine will write optimized sequences instead. |
| Cost allocation | `cost_allocations` (trip_order_id unique, estimated_amount, final_amount, allocation_method default `quantity_distance`) | **Usable** for P_i = C·(Q_i·D_i)/Σ(Q·D). Estimated vs final maps to estimated/confirmed split. |
| Vehicle availability windows | `vehicles.available_from/available_until`, `max_trip_duration_hours`, `return_available_from`, `cargo_restrictions` JSONB, `current_latitude/longitude` | **Usable.** |
| Booking acceptance | `bookings` (status, estimated_cost, confirmed_cost, accepted_at) | **Usable** — "confirmed only after acceptance" rides on existing booking/accept flows. |
| Standalone-cost baseline for savings | — | **Missing.** No per-shipment standalone price field anywhere. → Compute from a configurable rate card in engine config (documented estimate), do not invent DB columns in Phase 1. |
| Vehicle operating cost (per-km / fixed) | — | **Missing.** `vehicles` has no rate fields. → Use a configurable rate table keyed by `vehicle_type` in `configuration.py`; a DB column can be added later without engine changes. |
| Shipment volume (m³) | — | **Missing** (`vehicles.capacity_m3` exists, shipments don't). → Phase 1 is weight-only; volume compatibility deferred and noted as a limitation. |
| Loading/unloading durations | — | **Missing.** → Engine config default (e.g. 30 min/stop) with per-run override. |
| Cancellation history | `cancellation_records` with `cancellation_type` free text | **Usable.** |

**Conclusion: no database migration is required for Phases 1–8.** Everything persists
through existing tables. If real rate data is later wanted, that is a separate,
explicitly-approved migration.

## 3. Existing reusable functionality

- Auth/role dependencies and profile loading (`deps.py`).
- Trip/booking/shipment state machines and their history/cancel records.
- Row-locking patterns (`with_for_update`, IntegrityError→409) to copy for the
  optimization endpoints.
- `DecimalNumber` JSON convention; urgency normalization pattern.
- `FakeSession` test infrastructure for API-level tests without a DB.
- `optimization_runs` model is already wired into relationships (`Profile`,
  `Trip.optimization_run`) but has **no route using it yet** — the engine fills this gap.

## 4. Missing or conflicting fields (summary)

See table above. Nothing *conflicts*; gaps are handled by configuration, not schema
changes. One behavioral conflict to respect: `create_trip` currently forbids proposing a
trip to a transporter's own vehicle only; the engine must additionally respect the same
`pending`-only, no-active-assignment, capacity, and availability rules or it will create
rows the existing routes would reject.

## 5. Proposed file structure (all new files; no existing file rewritten except `main.py` router registration)

```
backend/app/optimization/            # PURE Python package — no FastAPI, no SQLAlchemy imports
    __init__.py
    data_models.py                   # Shipments/Vehicles/TripPlan/Stop/Solution/ObjectiveComponents (dataclasses)
    input_validation.py              # strict validation of raw input dicts (coords, quantities, deadlines)
    configuration.py                 # weights, SA schedule, rates, durations, seed defaults
    distance_matrix.py               # DistanceProvider protocol + Haversine + DeterministicTestProvider + cache
    compatibility.py                 # cargo compatibility (goods_type vs cargo_restrictions, perishable)
    constraints.py                   # ALL hard-constraint feasibility checks (explicit, not penalties)
    baseline.py                      # greedy baseline (upper bound / comparison)
    initial_solution.py              # feasible initial solution construction
    objective.py                     # normalized weighted objective + component breakdown
    route_optimizer.py               # per-trip PDP sequencing, time windows, load tracking
    simulated_annealing.py           # QISA core + 7 neighborhood operators + best-solution tracking
    cost_allocator.py                # P_i formula, rounding reconciliation, savings
    return_load_optimizer.py         # return-corridor matching → proposals only
    reoptimization.py                # cancellation/rejection/unavailability workflows
    result_validator.py              # invariant checker run on every result
    metrics.py                       # benchmark metrics (iterations, acceptance rate, time)
    service.py                       # ORM↔engine mapping + persistence + locking (ONLY module importing app.models)
backend/app/api/routes/optimization.py   # thin router: run/reopt/status endpoints
backend/tests/optimization/          # unit tests per module + randomized + e2e + invariant tests
```

Deliberate deviations from the suggested module list: `configuration.py` added (weights
and rates must live somewhere testable); a `service.py` adapter added so the pure engine
stays importable without DB — required because the existing test suite runs without a
database.

## 6. Phase-by-phase plan (with test gates)

| Phase | Content | Exit gate (must actually run) |
|---|---|---|
| 1 | data_models, input_validation, distance_matrix, compatibility, configuration | unit tests incl. invalid coords, zero/negative qty — **DONE: 94 tests passing (280 total incl. pre-existing suite)** |
| 2 | constraints (capacity, availability windows, overlap, compatibility, deadlines, duration, precedence) — **DONE: `constraints.py` oracle + shared `simulate_route` evaluator; 44 tests passing (324 total)** | full constraint test matrix |
| 3 | baseline + initial_solution (+ shared insertion.py utility) | greedy on fixtures; feasible start for every fixture | DONE: 39 tests passing (363 total) |
| 4 | objective + simulated_annealing + neighborhoods.py — **QISA as specified in §8 below**, all 7 neighborhoods, transverse-field tunneling, replica coupling, candidate sampling | DONE: 64 tests passing (427 total). QISA 174.67→59.56 energy on 6-shipment fixture; ablations verified (gamma=0, P=1, k=1) |
| 5 | route_optimizer (PDP sequencing, load-at-stop, repositioning, durations) | precedence/time-window/load tests | DONE: 20 tests passing (447 total); reuses simulate_route + oracle; deterministic local search |
| 6 | cost_allocator (P_i, reconciliation, savings) | allocations sum to trip cost incl. rounding, zero-weight cases | DONE: 25 tests passing (472 total); D_i = carriage distance on optimized route; ROUND_HALF_UP + largest-payer residual |
| 7 | return_load_optimizer | corridor/window/compat tests; proposals only | DONE: 27 tests passing (499 total); corridor-sampled deviation scoring; stale-proposal fingerprints; proposals never auto-confirm |
| 8 | reoptimization (cancel/reject/unavailable/remove; revalidate; replacement search) | history preserved; revised proposals require re-acceptance | DONE: 19 tests passing (518 total); protected-trip safeguards; transporter-rejection blocking; stale fingerprints |
| 9 | service.py + API route + persistence + advisory-lock concurrency guard | API integration tests with fakes; concurrent-run test; full existing suite still green | DONE: 35 tests passing (553 total); no DB migrations; Flutter trip_stops contract verified compatible |
| 10 | metrics, randomized property tests, performance timing, e2e | benchmark report artifact incl. QISA vs plain-SA vs greedy ablation; all invariant checks over randomized runs | DONE: report in PHASE10_BENCHMARK_REPORT.md; 560 passed / 3 skipped; live-DB E2E all checks passed |
| 11 | Flutter frontend integration (optimization trigger, proposals, accept/reject, return loads, route view) | Flutter analyze/test green; live-DB E2E of the app-level scenario; DTOs parse real API payloads | DONE: report in PHASE11_FLUTTER_INTEGRATION.md; 127 Flutter tests passed; live E2E all checks passed (fixed 2 reoptimize bugs it exposed); Chrome boot verified |

## 7. Risks to existing functionality

1. **Concurrency**: optimization writing trips while a transporter manually calls
   `POST /api/trips` → double assignment. Mitigation: same `with_for_update` locking on
   vehicles/shipments, rely on the existing partial unique index, plus a Postgres
   advisory lock around a run; handle `IntegrityError`→409 like existing routes.
2. **Confirmed-state corruption**: re-optimization must never touch trips in
   `accepted/in_transit/completed` or shipments in `booked/in_transit/delivered/cancelled`.
   Filtering lists is a hard rule, and `result_validator` asserts it.
3. **Stop-sequence semantics change**: engine-written `trip_stops` will be optimized
   (P1,P2,D1,D2 style), while the legacy `create_trip` writes interleaved sequences.
   The Flutter/assistant consumers read stops by `stop_sequence`; verify frontend
   rendering tolerance in Phase 9 before switching the UI to engine trips.
4. **Money precision**: engine computes in `Decimal` for allocations; distances/times in
   `float`. Round only at the allocation-reconciliation step, per existing convention.
5. **Naive vs aware datetimes**: DB columns are `timestamptz`; engine must require
   timezone-aware datetimes and reject naive ones at validation (a stated hard constraint).
6. **Test environment**: engine unit tests must not need a DB (existing suite runs
   DB-less); integration tests extend `FakeSession` rather than introducing SQLite.
7. **Environment instability**: the project `.venv` is broken (no interpreter) and
   `psycopg` was missing from the global Python — I installed `psycopg[binary]` to run
   the suite. Any new dependencies (none planned beyond stdlib) must keep `requirements.txt`
   honest.
8. **Honesty constraint**: results will label the algorithm "quantum-inspired simulated
   annealing (classical implementation)" — no quantum hardware or advantage claims.

## 8. Quantum-Inspired Simulated Annealing (QISA) — binding algorithm specification

This section is part of the approved plan. The optimizer must not degrade into a renamed
classical greedy or a plain SA implementation. It is a **classical simulation of a quantum
annealing process** (path-integral Monte-Carlo style); no quantum hardware or quantum
advantage is claimed anywhere in code, docs or UI.

### 8.1 Energy-based state representation (Hamiltonian)

A solution state σ (vehicle assignments + route sequences + unassigned set) is assigned
an energy

```
H(σ) = Σ_k  w_k · Ĥ_k(σ)          (weighted sum of normalized components)
```

where the components Ĥ_k are the objective terms of §6 of the spec: total route distance
(km), vehicle fixed cost (count/currency), deadline violation (shipments·hours),
empty-return distance (km), unassigned shipments (count), underutilization (fraction of
unused capacity per used vehicle), waiting time (hours), detour distance (km). Each
component is normalized (divided by a characteristic scale from `configuration.py`)
before weighting, so weights are dimensionless and comparable. **Hard-constraint
violations are not energy terms**: an infeasible state is rejected by the feasibility
oracle before energy is ever evaluated (E = +∞ by convention, never stored, never
accepted as current state).

### 8.2 Probabilistic transitions (Metropolis kernel)

Candidate states σ' are generated by stochastic neighborhood operators (§8.4). The
transition rule is the quantum-thermal Metropolis–Hastings kernel of the path-integral
formulation:

- ΔE = H(σ') − H(σ) ≤ 0 → accept always (every feasible improving move).
- ΔE > 0 → accept with probability `exp(−ΔE / T)` (Boltzmann factor), U(0,1) < p.
- Infeasible σ' → reject unconditionally, before ΔE is computed.

### 8.3 Temperature-controlled annealing schedule

Geometric cooling `T ← T · α` per temperature step (0 < α < 1), `iterations_per_temperature`
inner Metropolis steps, global caps on iterations and wall time, `final_temperature`
stop condition, configurable `seed` (one `random.Random(seed)` per replica for
reproducibility), and N independent multi-runs keeping the best feasible state.

### 8.4 Exploration operators (the move set)

All operators sample stochastically from the current state and must preserve the
pickup/delivery pair structure as candidate *pre-state* (final gate is the constraint
checker):

1. `relocate` — move one shipment (both its stops) to another vehicle/trip.
2. `swap` — exchange two shipments between two trips.
3. `merge` — concatenate two trips of one vehicle into one.
4. `split` — split a trip's shipments into two trips (second trip reuses vehicle after
   availability window; infeasible if the window forbids it).
5. `insert_unassigned` — place an unassigned shipment onto any compatible trip.
6. `remove` — eject a shipment from its trip to the unassigned pool.
7. `resequence` — reorder pickup/delivery stop sequence within a trip.

### 8.5 The quantum-inspired mechanisms (the differentiator)

These are the mechanisms that make the algorithm **quantum-inspired** and distinguish it
from ordinary classical SA. Each maps to a concrete, testable implementation:

| # | Quantum concept | Classical implementation in QISA | How it differs from plain classical SA |
|---|---|---|---|
| 1 | **Transverse field Γ (tunneling through energy barriers)** | A second annealing parameter Γ(t), cooled geometrically alongside T. While Γ > 0, the move kernel accepts *equal-energy and mildly worsening* moves with probability `exp(−ΔE / Γ_eff)` where `Γ_eff = Γ · f(ΔE)` — a tunneling channel independent of T. This lets the search pass through narrow low barriers that thermal hopping at low T cannot cross; Γ → 0 removes the channel, leaving pure Metropolis. | Plain SA has one stochastic channel (T). At low T it is trapped in the current basin; QISA retains a controlled fluctuation channel that crosses barriers *through* them rather than over them. Test: with γ disabled the ablation score is measurably worse on barrier fixtures. |
| 2 | **Path-integral replicas (Trotter slices)** | The quantum partition function at field Γ maps to a classical Ising model in one extra imaginary-time dimension with inter-slice coupling `J₊ = −T · ln tanh(Γ / (P·T))` (P = Trotter number). Implemented as `replicas = P` parallel solution states, each running the Metropolis kernel with its own temperature, plus an inter-replica **exchange/coupling move**: with probability derived from J₊, two adjacent replicas swap one shipment assignment (quantum fluctuation between time slices). | Plain SA is a single random walk. QISA is a population of coupled walks whose coupling strength is derived from the transverse field — the defining structure of simulated quantum annealing (path-integral Monte Carlo). Best feasible state is tracked across all replicas. |
| 3 | **Superposition-inspired candidate sampling** | Each move step samples a small cloud of k candidate perturbations from the operator set (k configurable, default 3) and *collapses* onto exactly one (weighted by their energies) before the accept/reject decision. | Deterministic single-candidate SA evaluates one neighbor per step; the sampling-and-collapse step makes the transition kernel depend on a local distribution over neighbors, not a single draw. |

Ablation switches (`gamma_initial=0`, `replicas=1`, `candidate_cloud=1`) MUST reduce QISA
to plain SA; Phase 10 includes this ablation in the benchmark to prove the mechanisms
are real, not cosmetic.

### 8.6 QUBO/Ising representation — investigated, narrowly adopted

A full QUBO of the complete PDP-with-time-windows problem would need binary variables
x_{v,s,i} (vehicle v, shipment s, stop slot i); capacity-at-every-stop, pickup-before-
delivery and time-window constraints become high-order penalty terms, the variable count
grows quadratically with route length, and the relaxation destroys the temporal structure
the constraint checker needs. **Verdict: a full QUBO model would be an incorrect/forced
formulation for this problem and is rejected.**

Where a binary Ising/QUBO formulation is *genuinely* well-posed is the **assignment
sub-problem** (grouping only, intra-route order handled by the PDP sequencer):

```
x_{v,s} ∈ {0,1}:  shipment s assigned to vehicle v
minimize  Σ_{v,s} c_{v,s} · x_{v,s}  +  Σ pairs q_{s,t} · x_{v,s} · x_{v,t}
subject-to penalties:  Σ_v x_{v,s} = 1 (each shipment once)
                       Σ_s q_s · x_{v,s} ≤ Q_v (capacity, quadratic penalty form)
```

This 2-local QUBO is a correct model of the grouping sub-problem. It is adopted as an
*optional Phase 4 operator* (a QUBO-flavored pairwise-gain move selector) and is kept
only if the Phase 10 ablation shows a measurable benefit; otherwise it is dropped and the
result documented. The replica/tunneling mechanisms (§8.5) do not depend on it.

### 8.7 Honesty constraints

- Algorithm name in output: `"quantum_inspired_simulated_annealing"`, version string
  separate; description: "classical simulation of quantum annealing; runs on CPU".
- No code path, log line, API field or UI text may use the words "quantum computer",
  "qubit hardware", "quantum advantage" or similar claims.
- The greedy baseline (Phase 3) is a benchmark/upper-bound only; it never feeds trips
  into persistence when QISA is enabled.

## Baseline verification run

```
$ python -m pytest tests/ -q   (in backend/, after installing psycopg[binary])
186 passed, 2 warnings in 2.52s
```
