# UX Simplification Progress

Baseline HEAD: `7b2e843` (`fix: stop picker label and value overlap on narrow screens`).
No phase commits have been made yet; all changes below are currently uncommitted in the working tree.

## Status by Phase

- **Phase 1 — Localization (Kannada default, Hindi, English): PARTIAL**
  - Done in working tree:
    - `pubspec.yaml`, `l10n.yaml`, `analysis_options.yaml` configured for `flutter_localizations`, `generate: true`, `shared_preferences`, and bundled `NotoSansKannada.ttf` / `NotoSansDevanagari.ttf`.
    - `lib/providers/locale_provider.dart`, `lib/screens/language/language_picker_screen.dart`, `lib/widgets/language_setting.dart`, `lib/l10n/l10n.dart`, `lib/app/router.dart`, `lib/main.dart`, `lib/app/theme.dart`, `lib/app/shells.dart`.
    - Localized auth, welcome, splash, shared, most requester screens, `porter_dashboard_screen.dart`, `porter_earnings_screen.dart`, `porter_profile_screen.dart`, `return_loads_screen.dart`, and `app_logo.dart`, `common.dart`, `pickers.dart`, `request_cards.dart`, `route_map.dart`.
    - `TRANSLATIONS_REVIEW.md` and `test/language_picker_test.dart` created.
  - Broken / Incomplete:
    - `lib/l10n/fragments/*.json` (`porter_home.json`, `porter_trips.json`, `post_request.json`, `requester_home.json`, `shared_widgets.json`) were not merged into `lib/l10n/app_en.arb`, `app_kn.arb`, `app_hi.arb`, and `flutter gen-l10n` was not run, causing 573 `flutter analyze --no-pub` errors and 6 test compilation failures.
    - Remaining unlocalized screens/widgets: `deviation_alert_screen.dart`, `journey_setup_screen.dart`, `optimiser_screen.dart`, `porter_find_loads_screen.dart`, `porter_trip_detail_screen.dart`, `porter_trips_screen.dart`, `route_control_screen.dart`, `matching_porters_screen.dart`, `charts.dart`, `timeline.dart`.
    - `TRANSLATIONS_REVIEW.md` needs to be updated with all final keys.

- **Phase 2 — Plain language: NOT STARTED** (some ARB strings still contain "Porter", "Requester", "corridor", "illustrative", etc.)

- **Phase 3 — Simple request flow: NOT STARTED** (`lib/screens/requester/post_request_screen.dart` still uses the old multi-field form).

- **Phase 4 — Big, clear controls: NOT STARTED** (some theme adjustments started in `lib/app/theme.dart`, full audit and fixes pending).

- **Phase 5 — Phone-first actions: NOT STARTED** (`url_launcher` not yet added).

- **Phase 6 — Errors, offline, first-run help: PARTIAL**
  - `lib/screens/onboarding/intro_screen.dart` and `/intro` route exist in the working tree; full error-mapping widget/retry UI and tests pending.

- **Phase 7 — Voice (optional): NOT STARTED**
