# UX Simplification Progress

Baseline HEAD before UX simplification: `7b2e843` (`fix: stop picker label and value overlap on narrow screens`).

## Status by Phase

- **Phase 1 — Localization (Kannada default, Hindi, English): DONE** (`94910e6`)
  - Merged all `lib/l10n/fragments/*.json` into `lib/l10n/app_en.arb`, `app_kn.arb`, `app_hi.arb` and localized the remaining 8 screens (`optimiser_screen.dart`, `deviation_alert_screen.dart`, `porter_find_loads_screen.dart`, `porter_trips_screen.dart`, `porter_trip_detail_screen.dart`, `journey_setup_screen.dart`, `route_control_screen.dart`, `matching_porters_screen.dart`).
  - Added `appLocalizationsDelegates` in `lib/l10n/l10n.dart` including `material_ui`'s `GlobalMaterialLocalizations.delegates` so `kn` and `hi` work cleanly.
  - Bundled `NotoSansKannada.ttf` and `NotoSansDevanagari.ttf` in `pubspec.yaml` and `lib/app/theme.dart`.
  - Updated `TRANSLATIONS_REVIEW.md` with all 1,270 keys.

- **Phase 2 — Plain language: DONE** (`c16f8e9`)
  - Replaced jargon across `app_en.arb`, `app_kn.arb`, `app_hi.arb` (`Porter` -> `Driver`, `Requester` -> `Sender`, `pooling` -> `Share the truck and save money`, `perishable` -> `Spoils quickly`, removed `demo`/`illustrative`, simplified route/planner terms).
  - Updated `porter_find_loads_screen.dart` and `matching_porters_screen.dart` to use `StatusChip` (icon + colour + localized word).

- **Phase 3 — Simple request flow: DONE** (`f1cc212`)
  - Simplified `lib/screens/requester/post_request_screen.dart` into 3 steps (`What are you moving?`, `From where, to where?`, `When?` + collapsed `More options`) followed by `Review & Send` (`You pay ₹X` + `See details`).
  - Added smart defaults (today's date, last-used locations & cargo tile) and mid-way draft persistence via `shared_preferences`.
  - Added `test/post_request_flow_test.dart` covering the 3-step flow with `PublishFakeApiClient`.

- **Phase 4 — Big, clear controls: DONE** (`3034067`)
  - Raised typography in `lib/app/theme.dart` (`bodyLarge`/`bodyMedium` >= 16sp, `bodySmall`/`label*` >= 14sp), primary `FilledButton` height to 56dp, `OutlinedButton`/`TextButton`/`IconButton` minimum sizes to >= 48dp.
  - Reduced `RequesterShell` and `PorterShell` in `lib/app/shells.dart` to 4 labelled tabs.
  - Added `LabeledIconButton` in `lib/widgets/common.dart` and updated `showConfirmDialog` in `lib/widgets/pickers.dart` for large two-button confirmations.

- **Phase 5 — Phone-first actions: DONE** (`6940cb3`)
  - Added `url_launcher: ^6.3.3` and Android `<queries>` (`tel` and `https`) in `android/app/src/main/AndroidManifest.xml`.
  - Added `lib/core/utils/phone_actions.dart` and wired `Call driver` / `Share on WhatsApp` on `request_detail_screen.dart`, `tracking_screen.dart`, and `porter_trip_detail_screen.dart` (hiding the Call button when no phone number exists).

- **Phase 6 — Errors, offline, first-run help: DONE** (`e3a1558`)
  - Added `lib/core/api/error_mapper.dart` (`friendlyErrorMessage`) mapping network, 401, 403, 5xx, and generic errors to plain-language strings in EN/KN/HI without exposing raw exceptions (`debugPrint` only).
  - Added Retry actions on offline banners and fixed first-run `/intro` routing in `lib/screens/language/language_picker_screen.dart`.
  - Added `test/error_mapper_test.dart`.

- **Phase 7 — Voice (optional): NOT STARTED** (left optional per instructions; Android mic permissions not added).
