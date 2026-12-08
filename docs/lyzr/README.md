# RaahSetu AI assistant (Lyzr) — setup guide

Senders and drivers can talk or type in the app. Saathi fills freight forms, opens screens, and prepares shipment posting and cancellation, vehicle registration, load claims, optimization, and trip start or completion. The user can confirm a prepared change by voice or with the **Confirm** button. Saathi then runs the same backend operation used by the app and opens the result.

```
Flutter app ──JWT──▶ FastAPI /api/assistant/*  ──x-api-key──▶ Lyzr agent (LLM)
   ▲  ▲                    │  ▲                                    │
   │  └─ actions: navigate, │  └──── validated envelope             │ tool calls
   │     form.patch,        ▼                                       ▼
   │     confirm card   assistant_* tables            /internal/agent/tools/*  (X-Agent-Key)
   └──── user taps Confirm ──▶ existing route functions (shipments / trips), as that user
```

* **The agent can read and propose. Only the backend writes**, and only after the
  user confirms in the app, by calling the *existing* `create_shipment` /
  `create_trip` code as that user (so every existing rule still applies).
* The Lyzr key, agent ids and tool secret live **only** in backend env vars.
* The user is never taken from the model: the tool gateway maps
  `lyzr_session_id → user` from the `assistant_sessions` table.

## What I saw in your Lyzr screenshots (read this first)

| Finding | What to do |
|---|---|
| **SuperFlow** (`voice-tool-call`) | The RaahSetu app branch routes the transcript to a sender or driver agent and dispatches any requested change to a named tool node. |
| **Voice agent** intro text reads `what caआज में आपकी मदद के लिए क्या कर सकता हूँ?` — a stray `what ca` prefix. | Delete the prefix. Use: `नमस्ते! मैं राहसेतु सहायक हूँ। बताइए, क्या करना है?` |
| Voice agent **Language = Hindi (hi-IN)** only. | That is single-language. For "any language" see *Voice* below. |
| Voice agent **Goal / Role / Instructions** are placeholder one-liners (and Goal text is duplicated into Instructions). | Replace with `prompts/requester.md` (or `porter.md`). |
| Voice agent has **no tools** attached. | Add the tools from `openapi/agent_tools.yaml` (below). |

## 1. Backend

```bash
cd backend
cp .env.example .env            # then fill in the ASSISTANT_* / LYZR_* values
python manage_db.py             # creates assistant_sessions / _pending_actions / _audit
```
Optional on Supabase: run `docs/lyzr/sql/enable_rls.sql` (see the file for why).

Set in `.env`:
```
ASSISTANT_ENABLED=true
LYZR_API_KEY=<from Lyzr Studio>
LYZR_REQUESTER_AGENT_ID=<agent id>
LYZR_PORTER_AGENT_ID=<agent id>
LYZR_AGENT_TOOL_KEY=<python -c "import secrets; print(secrets.token_urlsafe(48))">
LYZR_SUPERFLOW_ID=<voice-tool-call workflow id>
LYZR_SUPERFLOW_TOOLS_ENABLED=true
```
Everything is **off by default**. Kill switches: `ASSISTANT_ENABLED=false` (hides the
button), `ASSISTANT_WRITES_ENABLED=false` (read-only help, no proposals/confirms),
`ASSISTANT_REQUESTER_ENABLED` / `ASSISTANT_PORTER_ENABLED` per role.

With SuperFlow tools enabled, `manage_db.py` also installs the six callbacks in
`backend/migrations/superflow_tools.sql` on the app's Supabase database. If you
use the direct Studio agent tools described below, their existing FastAPI gateway
needs a URL that Lyzr can reach.

## 2. Lyzr Studio

Find the workspace API key under the organization menu → **Account & API Key**. For each role's Studio Builder agent, open **Deploy → Agent API** and read `agent_id` from the sample request. Add the key and IDs to the backend `.env`. Set `LYZR_SUPERFLOW_ID` to use the deployed SuperFlow for both roles. Leaving it empty selects the direct Studio agent API.

The app sends the transcript, verified account role, an opaque conversation ID,
the current app context, and a short-lived callback ticket to the SuperFlow.
`RaahSetu Sender Tools` routes shipment creation and cancellation. `RaahSetu
Driver Tools` routes vehicle registration, load claims, route optimization, and
trip updates. Each named HTTP Request node stages its arguments through a
dedicated Supabase RPC using the project's publishable key and the turn ticket.
The backend checks the tool's receipt against the agent's requested action,
validates the arguments and account permissions, and shows a confirmation.

### Direct Studio agent setup

1. **Create two agents** (Agent Studio): `raahsetu_requester_v1`, `raahsetu_porter_v1`.
   Paste `prompts/requester.md` / `prompts/porter.md`, then append `prompts/_context_block.md`.
   *Verify how Studio writes prompt variables; the files assume `{{variable}}`.*
   The backend sends these variables on every message: `user_name, role, locale,
   current_screen, form_state, lyzr_session_id, today, now_ist, timezone`.
2. **Tools**: add a custom tool from `openapi/agent_tools.yaml` (replace the `servers`
   URL). Auth = API key header **`X-Agent-Key`** = your `LYZR_AGENT_TOOL_KEY`.
   Give the requester agent: `get_profile, resolve_location, get_price_estimate,
   list_my_shipments, get_shipment, propose_create_shipment, escalate_to_human`.
   Give the porter agent: `get_profile, resolve_location, get_price_estimate,
   list_vehicles, list_available_loads, list_my_trips, propose_claim_load, escalate_to_human`.
   (A test checks the YAML matches the real routes, so it cannot drift silently.)
3. **Structured output**: if Studio supports a response schema, use `output_schema.json`.
   If not, the prompt already demands JSON; the backend repairs fenced/chatty JSON.
4. **Knowledge base** (optional): FAQs, glossary, how-to. Never put user data in it.
5. Run every case in `evals/cases.md` in the Studio playground before enabling for users.
6. Put the agent ids and API key in the backend `.env` (step 1).

## 3. Flutter app

```bash
flutter pub get          # new deps: speech_to_text, flutter_tts
flutter run
```
No new `env.json` keys. A "Saathi" mic button appears on signed-in screens only when
`/api/assistant/health` says enabled; on the post-request screen it is an app-bar icon.
Android: `RECORD_AUDIO` permission and recogniser/TTS `<queries>` were added to the manifest.

## Voice and "any language"

* **In-app:** the mic uses the phone's speech recogniser. The language menu includes Hindi, Kannada, English, Marathi, Tamil, Telugu, Bengali, Gujarati, Malayalam, Punjabi and Urdu. The Studio agent receives the selected language and can reply in the language spoken. Speech input and playback depend on the device's installed language support;
  the app tells the user when it is missing. Low-confidence transcripts are left in the
  box for the user to check instead of being auto-sent. Replies are spoken only if the
  speaker toggle is on.
* **Lyzr Voice agent (phone/web call): not connected.** A call has no signed-in app user,
  so it cannot be bound to an account, and I did not invent a way to do that (it would
  need a caller-verification step such as OTP, which is a product/security decision).
  Today it is fine as an FAQ/information line using only knowledge-base content, with
  **no** tools attached. For multilingual calls choose a multilingual STT/TTS in the
  pipeline instead of a single `hi-IN`.

## Safety properties (all covered by `backend/tests/test_assistant_*.py`)

* Agent output is re-validated: unknown/unsafe actions, other-role routes, unknown form
  fields and bad values are dropped; **`terms.accepted` can never be set**; model-made
  `confirm_action`/ids are discarded (confirmations come from the database).
* Confirm/cancel/read are scoped to the owning user (others get 404); confirm is
  idempotent (a retry never creates a second shipment), expires after 15 min, and a
  new proposal supersedes an older pending one.
* Gateway: `X-Agent-Key` (constant-time compare, closed if unset), session must be
  recent, role-scoped tools, server-side coordinates (model lat/lng ignored), control
  characters stripped from free text.
* Audit log stores event types and ids only, never message text; the escalation note
  is not stored. Per-user daily message cap (default 200).

## Not built / open items

* Shipment edits and trip cancellations are handled on their respective app screens.
* The form patch can set only fields the backend already saves (+ unit/category). Budget,
  volume, shelf-life and pooling are UI-only today; the agent is told it cannot set them.
* No "delete my assistant memory" endpoint: I could not verify a Lyzr memory-deletion API.
  Sessions are per-login and `assistant_*` rows can be deleted by user id.
* No per-IP rate limit (only the per-user daily cap); add one at your proxy.
* UI strings are English; greetings/suggestions come back in the chosen language.
* Prices are the app's existing illustrative formula (ported to Python, test-checked).
* **The Flutter UI code was not compiled or run** in the environment where it was
  written (no Flutter SDK). See the PR notes for the manual test checklist.
