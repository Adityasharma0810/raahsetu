# UX changes — RaahSetu

This document records the usability work done for low-literacy, non-technical
farmers and transporters on mid-range Android phones with patchy internet.
Each phase is one commit and keeps the backend API contract unchanged.

## Phase 1 — Kannada-first language support

### What changed

- Added `flutter_localizations` with generated ARB catalogs for English,
  Kannada and Hindi (`lib/l10n/app_en.arb`, `app_kn.arb`, `app_hi.arb`).
- Every user-visible string in `lib/screens` and `lib/widgets` is now a
  localized string: titles, buttons, validation errors, snackbars, dialogs,
  status labels, empty states and pickers.
- First launch shows a full-screen language picker with three large
  script-native buttons (ಕನ್ನಡ / हिन्दी / English) before the welcome or
  login screen. The choice is saved with `shared_preferences` and restored on
  the next launch.
- Both profile screens have a Language setting with the same three choices.
- Bundled Noto Sans Kannada and Noto Sans Devanagari as font fallbacks and
  raised text line heights so Kannada/Hindi vowel signs and descenders are
  not clipped.
- Location display names are translated; ids, API payload values and route
  paths are unchanged.
- `TRANSLATIONS_REVIEW.md` lists the copy and visual checks a human reviewer
  must complete.

### New dependencies

- `flutter_localizations` (Flutter SDK)
- `shared_preferences` `^2.3.2`

### Needs human review

- Native-speaker review of Kannada and Hindi copy, especially freight terms
  and place names.
- Real-device check for Kannada/Hindi glyph clipping and text truncation at
  large system font sizes.

### 5-minute usability script

1. Uninstall the app, install the new build and open it. Expect the language
   picker before anything else; tap **ಕನ್ನಡ**.
2. Close and reopen the app. It should stay in Kannada without showing the
   picker again.
3. Sign in as a sender, open **ಲೋಡ್ ಪೋಸ್ಟ್ ಮಾಡಿ**, and check that labels,
   validation messages and the date/location pickers are Kannada.
4. Open Profile, tap **ಭಾಷೆ**, switch to **हिन्दी**. The whole app should
   change immediately; go back and confirm screens remain Hindi.
5. Switch to English, then back to Kannada. Restart the app and confirm the
   last choice was kept.
6. On a phone set to a large font size, open the welcome, post-request and
   earnings screens. No text should be cut off or overlap.
