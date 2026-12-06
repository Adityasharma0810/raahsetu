# RaahSetu AI assistant (Lyzr) — setup guide

Users talk or type in Hindi, Kannada, English (or another Indian language); the
assistant answers in that language, **fills the post-request form**, **navigates
the app**, answers questions about their loads/trips, and can **propose** posting
a request or claiming a load. Nothing is created until the user taps **Confirm**.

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
| **SuperFlow** ("Form Assist"): *Custom tool / Custom tool 1 / Custom tool 2* all say **"no tool selected"**, Knowledge Base says **"no KB selected"**, Hacker News says "no action yet". | The flow is a skeleton: it can't call anything yet. I did **not** wire the app to it. A SuperFlow is a pipeline you trigger and wait on; for a chat that must also drive the UI, a plain **Agent + tools** gives faster replies and a stable JSON contract. Keep the flow for background jobs (e.g. nightly summaries) if you like. |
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
```
Everything is **off by default**. Kill switches: `ASSISTANT_ENABLED=false` (hides the
button), `ASSISTANT_WRITES_ENABLED=false` (read-only help, no proposals/confirms),
`ASSISTANT_REQUESTER_ENABLED` / `ASSISTANT_PORTER_ENABLED` per role.

Lyzr must reach the gateway over the internet. In development expose it with a
tunnel (ngrok / Cloudflare Tunnel) and use that URL below.

## 2. Lyzr Studio (I cannot do this part for you)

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

* **In-app (built):** the mic uses the phone's speech recogniser. The language menu
  picks the *recognition* language (हिन्दी, ಕನ್ನಡ, English, मराठी, தமிழ், తెలుగు). The agent replies in
  whatever language the text is in. Phones need that language's voice pack installed;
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

* Trip actions by voice (start/complete/cancel), shipment cancel/edit: deliberately
  out of this first version.
* The form patch can set only fields the backend already saves (+ unit/category). Budget,
  volume, shelf-life and pooling are UI-only today; the agent is told it cannot set them.
* No "delete my assistant memory" endpoint: I could not verify a Lyzr memory-deletion API.
  Sessions are per-login and `assistant_*` rows can be deleted by user id.
* No per-IP rate limit (only the per-user daily cap); add one at your proxy.
* UI strings are English; greetings/suggestions come back in the chosen language.
* Prices are the app's existing illustrative formula (ported to Python, test-checked).
* **The Flutter UI code was not compiled or run** in the environment where it was
  written (no Flutter SDK). See the PR notes for the manual test checklist.
