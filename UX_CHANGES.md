# UX changes — RaahSetu

This document records the usability work done for low-literacy, non-technical
farmers and transporters on mid-range Android phones with patchy internet.
Each phase is one commit and keeps the backend API contract unchanged.

## Phase 1 — Kannada-first language support (`94910e6`)

- Added `flutter_localizations` with generated ARB catalogs for English,
  Kannada, and Hindi (`lib/l10n/app_en.arb`, `app_kn.arb`, `app_hi.arb`).
- Localized every user-visible string in `lib/screens` and `lib/widgets`.
- Added first-launch language picker (`lib/screens/language/language_picker_screen.dart`)
  with three large script-native buttons (ಕನ್ನಡ / हिन्दी / English), persisted via
  `shared_preferences`, plus a Language switcher in both profile screens.
- Bundled `NotoSansKannada.ttf` and `NotoSansDevanagari.ttf` as font fallbacks.
- Translated location display names while keeping stored IDs and API payloads unchanged.
- Listed all 1,270 keys in `TRANSLATIONS_REVIEW.md`.

## Phase 2 — Plain language (`c16f8e9`)

- Replaced jargon: `Porter` -> `Driver`, `Requester` -> `Sender`,
  `pooling` -> `Share the truck and save money`, `perishable` -> `Spoils quickly`,
  `optimiser`/`corridor`/`deviation` -> everyday phrases, and removed `demo` / `illustrative`.
- Ensured status chips (`StatusChip`) always show icon + colour + word.

## Phase 3 — Simple 3-step request flow (`f1cc212`)

- Rebuilt `lib/screens/requester/post_request_screen.dart` into 3 steps:
  1. **What are you moving?** Big category tiles (Vegetables, Fruits, Grain, Milk & dairy, Other) + `+/-` quantity controls.
  2. **From where, to where?** Two big location buttons, a `Swap places` button, and a route map preview.
  3. **When?** Today / Tomorrow / Pick a date + collapsed **More options** (spoils quickly, flexible pickup, vehicle preference, share truck, notes).
  4. **Review & Send** showing `You pay ₹X` with a `See details` price breakdown sheet.
- Added smart defaults (today's date, last-used locations and cargo type) and mid-way draft persistence via `shared_preferences`.

## Phase 4 — Big, clear controls (`3034067`)

- Updated `lib/app/theme.dart`: body text >= 16sp, labels >= 14sp, primary buttons 56dp, all touch targets >= 48dp.
- Reduced bottom navigation bars in `lib/app/shells.dart` to 4 labelled tabs.
- Added `LabeledIconButton` in `lib/widgets/common.dart` and large two-button destructive confirmation dialogs in `lib/widgets/pickers.dart`.

## Phase 5 — Phone-first actions (`6940cb3`)

- Added `url_launcher: ^6.3.3` and Android `<queries>` (`tel`, `https`) in `android/app/src/main/AndroidManifest.xml`.
- Added `Call driver` (`tel:`) and `Share on WhatsApp` (with localized prefilled message) on `request_detail_screen.dart`, `tracking_screen.dart`, and `porter_trip_detail_screen.dart`, hiding Call buttons when no phone number is present.

## Phase 6 — Errors, offline, first-run help (`e3a1558`)

- Added `lib/core/api/error_mapper.dart` (`friendlyErrorMessage`) mapping network/API errors to plain language in EN/KN/HI without showing raw exceptions to users.
- Added Retry actions on offline banners and fixed first-run `/intro` routing in `language_picker_screen.dart` for the skippable 3-screen picture intro (`lib/screens/onboarding/intro_screen.dart`).

## Phase 7 — UI Polish & Interactive Route Map (`c96ea17` + working tree)

- **Request flow & main screen polish (`c96ea17`):**
  - Added colourful category tiles (including `Flowers`), animated selection scale + check badge, `kg`/`tonne` unit toggle, and quick-pick weight chips (`50 kg`, `100 kg`, `500 kg`, `1 tonne`) on Step 1.
  - Added animated progress bar (`Step X of 3`), `PageIntro` icon headers, `AnimatedSwitcher` step transitions, `TapScale` + light haptic feedback, bottom-sheet calendar picker on Step 3, disabled-until-valid Next button with inline hint, and animated success screen with `Track my request`.
  - Added lightweight pulsing `SkeletonListPlaceholder` in `LoadingState` and `leadingIcon` headers across `My Requests`, `Find Loads`, `Trips`, and `Notifications`.
- **Interactive Route Map (`flutter_map` + OSRM `RouteService`):**
  - Added `lib/core/services/route_service.dart` (OSRM driving route with 6s timeout, in-memory cache, and local haversine straight-line fallback).
  - Upgraded `lib/widgets/route_map.dart` to `flutter_map` with OpenStreetMap raster tiles (`com.raahsetu.app` user agent, attribution), offline light-canvas fallback, green `From` / red `To` / numbered stop markers, animated polyline (dashed when approximate), pinch/drag/double-tap zoom, recenter button, distance+time chip, and animated vehicle marker on `TrackingScreen`.
  - Wired `RouteMap` into Step 2 (with tappable town markers & chips), `Review & Send`, `RequestDetailScreen`, `TrackingScreen`, and `PorterTripDetailScreen`.

> [!WARNING]
> **Development/Demo Tile & Routing Providers:** OpenStreetMap public raster tiles (`tile.openstreetmap.org`) and the public OSRM demo server (`router.project-osrm.org`) are for development/demo use only and must be replaced with a hosted tile and routing provider (with SLA/terms) before a real production launch.

## New dependencies

- `flutter_localizations` (Flutter SDK)
- `shared_preferences: ^2.3.2`
- `url_launcher: ^6.3.3`
- `flutter_map: ^8.4.0`
- `latlong2: ^0.10.1`

## Driver-side Bug Fixes (Reroute, Driver-first Wording, Route Cards)

- **Bug 1 — Real `PATCH /api/trips/{trip_id}/reroute` endpoint & provider:**
  - Added `PATCH /api/trips/{trip_id}/reroute` in `backend/app/api/routes/trips.py` (`TripRerouteRequest` in `backend/app/schemas/trip.py`) with row-level `FOR UPDATE` locking, ownership/role enforcement, `accepted`/`in_transit` status guard (409), 404/403/422 responses, `Decimal`/`None`-safe updates, and JSON number serialization.
  - Added `TripsApiRepository.rerouteTrip(...)`, implemented `FreightNotifier.confirmReroute(...)` (removed `UnsupportedError` stub), removed `simulateDelay(...)` from `RouteControlScreen`, and mapped 403/404/409/422/network errors via `friendlyErrorMessage` with inline Retry banners.
- **Bug 2 — Driver-first wording on route alert & porter screens:**
  - Rewrote `dev_*` and `rc_*` strings in `lib/l10n/app_en.arb`, `app_kn.arb`, `app_hi.arb` to speak directly to the driver (`You are off the planned route`, `Get back to the route`, `Take the new route`, `Tell the sender about the delay`, reasons: `Traffic` / `Road closed` / `Wrong turn` / `Other`).
  - Also rewrote unused `porterHome_*` deviation strings (`porterHome_driverDeviationAlert`, `porterHome_driverOffRoute`, `porterHome_deviationDetectedMessage`, `porterHome_assignedDriver`, `porterHome_tripStatusLine`, `porterHome_reasonDriverError`, `porterHome_deviationBannerMessage`, `porterHome_instructDriverToReturn`, `porterHome_recordingDetour`, `porterHome_acceptDetour`, `porterHome_alertSentToDriver`, `porterHome_sendAlertToDriver`, `porterHome_deviationHandled`, `porterHome_deviationHandledMessage`, `porterHome_openRouteControl`, `porterHome_noLiveTracking`, `porterHome_detourAccepted`, `porterHome_navigationNotConnected`) to the same driver-first standard in all three languages.
  - Removed the fake `'P'` `Assigned driver` card and invented `4.2 km` / `18 min` / `Detected near Nelamangala` text; replaced the fake SMS snackbar on `DeviationAlertScreen` with `shareOnWhatsApp`.
- **Bug 3 — Trip cards show `Start → End` instead of raw UUIDs:**
  - Added `lib/core/utils/trip_route_helper.dart` (`tripRouteEndpoints`, `formatTripRouteTitle`, `tripRouteTitleFromTrip`, `localizeLocationName`, `localizedTripStatus`).
  - Updated `_TripSummaryCard` (`porter_dashboard_screen.dart`), `_TripCard` (`porter_trips_screen.dart`), `porter_trip_detail_screen.dart` (AppBar shows route; full Trip ID appears only inside as a copyable `Trip ID` row), `deviation_alert_screen.dart`, `route_control_screen.dart`, and `tracking_screen.dart`.

## What still needs human review

- Native-speaker review of Kannada and Hindi copy in `TRANSLATIONS_REVIEW.md`.
- Real-device check for Kannada/Hindi glyph clipping at 1.5x–2.0x system font size.
- Live phone call (`tel:`) and WhatsApp handoff on a physical Android device.

## 5-minute usability test script (with a real farmer)

1. **First launch (1 min):** Freshly install and open the app. Hand the phone to the farmer without instructions. Observe if they immediately tap **ಕನ್ನಡ** (or their language) and swipe or skip the 3-picture intro.
2. **Post a load (2 min):** Ask them to send 100 kg of vegetables from their nearest town to Bengaluru today. Watch if they use the category tiles, `+/-` buttons, location pickers, and `Today` button without needing help.
3. **Price & send (30 sec):** On **Review & Send**, ask "How much will this cost?" and verify they immediately spot **You pay ₹X** and tap **Send request**.
4. **Phone-first action (1 min):** Open the created request and ask them how they would share it with a neighbour or call the driver. Verify **Share on WhatsApp** opens with a Kannada message.
5. **Patchy internet recovery (30 sec):** Turn on Airplane mode, pull to refresh on Home, and verify a plain-language "No internet" message with a big **Try again** button appears (no English error codes).
