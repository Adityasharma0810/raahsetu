# Baseline measurement (Phase 0 — no code changes)

Date: 2026-11-30. All commands were run from the repository root unless noted.

## Toolchain

Installed Flutter SDK **3.50.1 stable** (`ae9b586f34`) with **Dart 3.14.0**, matching
`.metadata` and the `pubspec.yaml` constraint `sdk: ^3.14.0`. `material_ui: 1.11.1`
resolves correctly — no constraint or import change was needed.

`flutter pub get` → exit 0 (`pub_get_baseline.txt`).

## Flutter analyzer (`flutter analyze --no-pub > analyze_baseline.txt`)

Exit code 1, **22 issues total** (the team report of ~1,000 problems does not reproduce):

| Severity | Count |
|---|---:|
| error | 0 |
| warning | 0 |
| info | 22 |

By lint rule:

| Rule | Count |
|---|---:|
| `use_null_aware_elements` | 13 |
| `deprecated_member_use` | 5 |
| `unintended_html_in_doc_comment` | 1 |
| `prefer_final_fields` | 1 |
| `use_build_context_synchronously` | 1 |
| `unnecessary_string_interpolations` | 1 |

By file (all files with issues):

| File | Count |
|---|---:|
| `lib/providers/freight_provider.dart` | 11 |
| `lib/screens/auth/onboarding_screen.dart` | 4 |
| `lib/core/constants/api_config.dart` | 1 |
| `lib/main.dart` | 1 |
| `lib/screens/porter/porter_profile_screen.dart` | 1 |
| `lib/screens/porter/return_loads_screen.dart` | 1 |
| `lib/screens/porter/route_control_screen.dart` | 1 |
| `lib/screens/requester/requester_profile_screen.dart` | 1 |
| `lib/screens/requester/tracking_screen.dart` | 1 |

Top 20 file list is the full list above (only 9 files have any issues).

## Flutter tests (`flutter test > test_baseline.txt`)

Exit code 0: **68 tests passed, 1 skipped, 0 failed**.

The one skipped test is `a published request reaches the porter load pool and can
be cancelled` in `test/widget_test.dart`, skipped with the reason
`Full flow requires live backend; stub existence verified above.` It does not
exercise a flow; it only checks provider types. Per the task instructions this
test is updated (not deleted) in a later phase to assert real API-backed
behaviour. Golden tests pass without comparison because comparison is opt-in
via `--dart-define=GOLDEN_COMPARE=true`; no golden has been updated.

Failing tests: **none**.

## Backend tests

The existing `backend/.venv_macos` was reused (packages installed/verified with
`pip install -r backend/requirements.txt`, Python 3.15.2). From `backend/`:

`.venv_macos/bin/python -m pytest tests -v > pytest_baseline.txt`

Exit code 0: **5 passed, 0 failed, 1 dependency deprecation warning**
(`starlette.testclient` + `httpx`). Tests: `test_auth_required.py::test_profiles_me_requires_auth`,
`test_health.py::test_root`, `::test_health`, `::test_health_db_connected`,
`::test_health_db_disconnected`.

## Notes on the real defect surface

The analyzer/test baseline is small, but the review notes in `.agents/` and a
manual read confirm real functional gaps that static analysis does not catch:
stub mutation methods in `lib/providers/freight_provider.dart`, a silent-success
cancel TODO, no error surfacing in `FreightNotifier.build()`, and thin backend
route tests. These are tracked in the phases below.
