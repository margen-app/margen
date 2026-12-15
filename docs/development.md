# Development setup

Margen has one iPhone app target written in Swift with a UIKit
interface, and a local REST server. Use Xcode 16 or later on macOS and an iOS 17
or later simulator. The REST server uses Node.js 22 or later and only its
built-in HTTP and fetch APIs.

> **Interface:** Inicio, Biblioteca, Cuenta, and Mi Repaso use Storyboard
> scenes. Main defines tabs and navigation controllers. See the
> [migration plan](../refactorizacion/README.md) for the remaining work. The UIKit page records the simulator build and test
> result from its integration baseline; run the checks below for evidence about
> the checkout you intend to ship. Device smoke checks remain separate.
> [Programmatic UIKit interface](uikit-migration.md)
>
> For the system view, read [Architecture and data flow](architecture.md).

## Run locally

1. Open the project from the repository root with `open Margen.xcodeproj`.
   Select the shared **Margen** scheme and run it on an iPhone simulator. Xcode
   resolves the pinned **Readium Swift Toolkit 3.11.1** package on first use.
2. In **Biblioteca**, import one of:
   - a UTF-8 TXT file with blank lines between paragraphs; UTF-16 with a
     byte-order mark also decodes,
   - a reflowable EPUB without DRM, or
   - a simple, single-column digital PDF.
   Drag a file onto the simulator to make it available in Files. Long documents
   start with the first chapter or page batch and continue importing in the
   background. The reader can open the available text immediately.
3. Copy `backend/.env.example` to `backend/.env`. Set `DEEPSEEK_API_KEY` for
   **Claro**, **Pista**, **Explícalo tú**, and **Repaso**, and
   `DEEPGRAM_API_KEY` for cloud speech. The two providers are independent.
4. From the repository root, run
   `node --env-file=backend/.env backend/server.mjs`.
   Check the local server with `curl http://localhost:8787/health`.

When `MARGEN_API_TOKEN` is set, every `/v1` route requires
`Authorization: Bearer <token>` (or an `X-Margen-Token` header). `/health`
stays public. The iOS target reads the token from the `MARGEN_API_TOKEN` build
setting, which the app sends as a Bearer header. Leave the backend variable
unset only for an unprotected local test on a trusted network: the server
listens on all interfaces (`0.0.0.0`), not only loopback. To test protected
local routes, configure the same value in the backend environment and iOS build
setting. Set it in Railway for a protected deployment and rotate both sides
together. A value embedded in an app build can be extracted; this shared token
is an access gate, not a provider secret or user identity, and it does not
protect externally reachable paid routes by itself. Add server-side
authentication and usage controls before exposing paid routes publicly:

```sh
curl -s -X POST "$MARGEN_API_BASE_URL/v1/pista" \
  -H "Authorization: Bearer $MARGEN_API_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"paragraph":"La fotosíntesis convierte la luz en energía química."}'
```

The server talks to any OpenAI-compatible chat-completions endpoint. Set
`DEEPSEEK_BASE_URL` to the HTTPS API base URL, which may include a version path
such as `/v1`. The server appends `/chat/completions`. Set `DEEPSEEK_MODEL` to
the exact model identifier expected by that endpoint. Paragraph help and
**Repaso** require the base URL, model, and API key. The server uses the
standard chat-completions payload and does not add provider-specific options.
It never exposes the key to the app. Deepgram voices for Spanish and English are
configurable in the same environment file.
[DeepSeek API](https://api-docs.deepseek.com/)
[Deepgram voices](https://developers.deepgram.com/docs/tts-models)
[Readium Swift Toolkit](https://github.com/readium/swift-toolkit)

### Optional accounts and usage statistics

Reading never requires an account. The **Cuenta** screen appears from the
person button in **Inicio**, and the feature stays inert until a project is
configured.

1. Create the team's Supabase project and enable the email/password provider.
   Keep the service-role secret out of the app.
2. Set the public values on the **Margen** target:
   `MARGEN_SUPABASE_URL=https://<project>.supabase.co` and
   `MARGEN_SUPABASE_ANON_KEY=<publishable key>`. Xcode substitutes them into
   `Info.plist`; they are public client values. The client sends this key only
   in the `apikey` header, so both a publishable key (`sb_publishable_…`) and a
   legacy `anon` JWT work; a publishable key must never travel as a Bearer
   token because it is not a JWT.
3. On the backend, set `SUPABASE_URL` and either `SUPABASE_JWT_SECRET` (legacy
   HS256 projects) or `SUPABASE_JWKS_URL` (asymmetric keys). Set `DATABASE_URL`
   to the Railway PostgreSQL connection string; `DATABASE_SSL=require` only for
   a public proxy, not for `*.railway.internal`.
4. Install the backend once:
   `npm install --prefix backend`. Pending migrations run when the server
   starts, so a Railway deploy applies them automatically; for a local
   database you can also apply them by hand with
   `npm run migrate --prefix backend`.
5. Start the server with
   `node --env-file=backend/.env backend/server.mjs`. Statistics stay disabled
   until a reader opts in on **Cuenta**.
6. Moderation is separate from the reader. Set `MARGEN_ADMIN_TOKEN` (at least 32
   random bytes) and `SUPABASE_SERVICE_ROLE_KEY` on the backend only. The
   dashboard sends the admin token as `Authorization: Bearer …` to
   `/v1/admin/accounts/{userId}/ban`, `/unban`, or `/delete`; it never receives
   the service-role key. A ban applies on the next request because the backend
   stores and checks the state, and Supabase is updated afterwards only so
   credentials stop refreshing. See
   [account bans and deletion](account-ban-and-deletion-plan.md) for the full
   contract.

```sh
curl -s -X POST "$MARGEN_API_BASE_URL/v1/admin/accounts/$USER_ID/ban" \
  -H "Authorization: Bearer $MARGEN_ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"reason":"abuso"}'
```

The app sends the Supabase access token in `X-Supabase-Auth` and keeps
`MARGEN_API_TOKEN` in `Authorization`. AI and speech still work when the token
is missing or stale; that spend is stored as unassociated unless the account
enabled statistics. The analytics
routes require a verified token and an active consent record. See
[accounts and statistics](accounts-and-analytics-plan.md) for the event
whitelist, retention, and the full env table.

On a physical iPhone, select your signing team in **Signing & Capabilities**.
If needed, give the target a unique bundle identifier. For REST on an iPhone,
point the `MARGEN_API_BASE_URL` build setting at a reachable HTTPS instance of
the backend. The starter server binds to all interfaces (`0.0.0.0`); use it only
on a trusted network. An externally reachable server needs server-side access
and usage controls before the team exposes paid provider routes.

The versioned iPhone build settings currently point at the Railway instance
(`https://margen-production-6f5805be.up.railway.app`). The app sends the shared
`MARGEN_API_TOKEN` as a Bearer header, but the token is embedded in the app and
can be extracted and reused. It does not limit access to the shipped build or
protect paid routes by itself. Do not expose those routes publicly until
server-side authentication and usage controls are in place. Check the connection
first with
`curl https://margen-production-6f5805be.up.railway.app/health`, then test
**Claro** and **Escuchar con Deepgram** in Margen.

For a private demo on a tailnet instead, run the backend on the Mac and then run
`tailscale serve --bg --http=8787 8787`. Override the device build setting with
`http://macbook.tail3e3fd2.ts.net:8787`; the matching ATS exception stays in
`Info.plist`. Stop sharing the backend with `tailscale serve --http=8787 off`
after the demo.

## Code map

The table maps the files that hold each responsibility.

| Location | Responsibility |
| --- | --- |
| [App](../Margen/App/AppDelegate.swift) | Launch transition, the three-tab shell, and one navigation stack per tab. |
| [Theme](../Margen/App/AppTheme.swift) | Single owner of the shared warm accent, the reading-paper color, and the spacing scale. |
| [Views](../Margen/Views) | **Inicio**, **Biblioteca** (with a confirm-then-commit deletion), the **Repaso** tab root, reader, paragraph help, imported-page OCR, and a single-page PDF preview. |
| [Reader view model](../Margen/Views/ReaderViewModel.swift) | Bounded paragraph windows, saved position, section jumps, display-block segmentation, and import refresh. |
| [Persistence](../Margen/Data/Persistence.swift) | Current Core Data model v3; explicit detection and migration flow with inferred mappings from reproduced v1 and v2 schemas; document/paragraph identity, annotations, reviews, and prepared-audio state. |
| [Document importer](../Margen/Data/DocumentImporter.swift) | TXT decoding, PDF page text extraction, paragraph splitting, and legacy import helper. |
| [Import engine](../Margen/Data/ImportEngine.swift) | Progressive TXT/PDF/EPUB import, per-batch saves, cursor/resume, and cancellation. |
| [EPUB extraction](../Margen/Data/EPUBExtraction.swift) | Readium opening and one-reading-order-resource-at-a-time text extraction. |
| [OCR](../Margen/Data/ScannedPageOCR.swift) | Bounded, on-device Vision recognition for PDF pages without selectable text. |
| [Review models](../Margen/Data/ReviewModels.swift) | Review/answer payloads, question and citation validation, saved-review validation, and number audit. |
| [Reader API](../Margen/Services/ReaderAPI.swift) | App-side REST client with request limits, consent-bound payloads, and response validation. |
| [Speech](../Margen/Services/ParagraphSpeech.swift) | Deepgram MP3 chunks, pause/resume/speed/cancel, and native speech with word highlighting inside the selected display block. |
| [Whole-book audio](../Margen/Services/BookAudioPreparation.swift) | Separate per-document opt-in, bounded cancellable Deepgram queue, persisted chunk state, resume, retry, and local cleanup. |
| [Auth](../Margen/Services/SupabaseAuth.swift) | Supabase email/password client, Keychain-backed session, refresh, and the optional account entry point for provider attribution. |
| [Analytics](../Margen/Services/Analytics.swift) | Consent per account, durable outbox, interval events, and opt-in upload to the Node backend. |
| [Account screen](../Margen/Views/AccountViewController.swift) | Sign-in, sign-up, optional username, statistics consent, and sign-out. |
| [Reminders](../Margen/Services/ReadingReminder.swift) | Optional local notification to return to the document in 24 hours. |
| [REST server](../backend/server.mjs) | Node entry point. |
| [REST routes](../backend/app.mjs) | Validation, provider adapters, timeouts, response checks, and audio forwarding. |

The server exposes:

| Route | Request | Response |
| --- | --- | --- |
| `GET /health` | — | `{"status":"ok"}` |
| `POST /v1/claro` | `{"paragraph":"..."}` | `{"text":"..."}` |
| `POST /v1/pista` | `{"paragraph":"..."}` | `{"hint":"..."}` |
| `POST /v1/explica` | `{"paragraph":"...","explanation":"..."}` | strengths, gaps, and verified quotes |
| `POST /v1/repaso` | `{"title":"...","paragraphs":[{"id":"...","text":"..."}]}` | three validated questions |
| `POST /v1/speech` | `{"paragraph":"...","language":"es"}` | MP3 audio |
| `POST /v1/analytics/consent` | `{"granted":true,"policyVersion":"2026-12-09","expectedUpdatedAt":"<observed ISO row>"}` | consent state, or `409 consent_conflict` with the current state |
| `POST /v1/analytics/events` | `{"events":[{"id":"...","type":"app_active","occurredAt":"...","schemaVersion":1,"fields":{}}]}` | `{"accepted":n,"inserted":n}` |
| `GET /v1/account/session` | — | account and consent state |

Paragraph-help requests carry only the reader-selected block and, for
**Explícalo tú**, the explanation the reader submits. **Repaso** sends only the
bounded, already-read section after separate consent. Paragraph speech sends a
selected block after its confirmation. Whole-book audio is a different,
off-by-default action: after its separate disclosure and opt-in, the app sends
the document text to Deepgram in bounded chunks, one request at a time. The
source file itself is not uploaded as one file. Long paragraphs are split only
for display in the reader; the original paragraph, saved position, and
citations keep their identity.

The statistics consent row is account-wide. The app reads it with
`GET /v1/account/session` before any batch, only writes it for an explicit change
the reader made (with `expectedUpdatedAt` protecting an unseen revocation), and
sends `X-Margen-Analytics-Consent: denied` on AI and speech requests while a
local opt-out is still syncing. The backend still requires a verified identity
and its own active grant, so that header can only restrict attribution. The
consent decision is a single atomic compare-and-set in the persistence layer:
a grant applies only against the row it observed, a revocation always applies,
and every explicit opt-out advances `updatedAt`, so a stale in-flight grant
cannot revive a revoked account. The event batch and provider attribution use
the same row as a write gate: they lock it and re-check the current grant and
policy version in the transaction that writes, so an opt-out cannot commit
between a check and its write. A write that already committed (an event or an
attributed usage row) stays, which is the documented in-flight boundary.

To demonstrate the REST path without the app, with the server running:

```sh
curl -s http://localhost:8787/health
curl -s -X POST http://localhost:8787/v1/pista \
  -H 'Content-Type: application/json' \
  -d '{"paragraph":"La fotosíntesis convierte la luz en energía química."}'
```

The second request returns 503 until a provider key is configured; that is the
intended failure state, not a missing route. Core Data is demonstrated in the
app by importing a document, moving to a later paragraph, and reopening after
relaunch; the XCTest suite also reopens a SQLite store and migrates a v1 store.

## Automated checks

The backend tests use deterministic provider mocks and do not call real
services:

```sh
node --test backend/test/*.test.mjs
```

The accounts and statistics checks add token verification (HS256 and JWKS),
consent, the event allowlist, deduplication, request limits, and reported token
usage. They also cover the atomic consent compare-and-set: one store call per
decision, a stale grant losing to a revocation, an already-false opt-out still
advancing the version, initial opt-in, and harmless retries. The write gate has
its own regressions: the event insert and the provider usage attribution are
decided inside the store write, so a revocation committed before them writes no
event and leaves the usage unassociated, while a committed write stays. A
scripted pool checks that the PostgreSQL adapter locks the consent row and
writes in one transaction. Four PostgreSQL integration test cases check the
migration, unique keys, cascade behavior, the concurrent grant/revoke race, the
event/revocation and usage/revocation interleaving, and the moderation saga:
tombstone survival, cascades, anonymous spend retention, and a purge waiting on
an in-flight account lock. They run only when
`MARGEN_TEST_DATABASE_URL` points at a disposable database:

```sh
MARGEN_TEST_DATABASE_URL=postgresql://user:pass@localhost:5432/margen_test \
  node --test backend/test/postgres.integration.test.mjs
```

The iOS build and XCTest check runs on macOS:

```sh
xcodebuild -resolvePackageDependencies -project Margen.xcodeproj -scheme Margen
xcodebuild test \
  -project Margen.xcodeproj \
  -scheme Margen \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -resultBundlePath TestResults.xcresult
```

The [Margen CI workflow](../.github/workflows/ios.yml) runs the Node suite on
Ubuntu and the simulator build/test on a macOS runner. It selects an available
iPhone simulator dynamically and uploads `TestResults.xcresult` as the test
artifact. No provider credentials are needed for CI.

The XCTest suite covers TXT, digital PDF, and EPUB import; stable IDs; progressive
resume; the reproduced v1 schema migration; reader windowing and saved position;
display-block segmentation and exact reconstruction; block paging within a
paragraph, across paragraphs, and across window edges; tab and citation routes
and their shared citation context; Claro/Pista/Explícito request bodies; network
failure mapping; review validation and saved attempts; citation and number
checks; and Deepgram chunking. The account/analytics regressions cover the
whitelisted event wire shape, per-account consent, the durable outbox, dropping a
previous account's queue on sign-out, Supabase password and refresh grants, error
mapping, reconciling a cached grant against a server revocation, never rewriting
consent on a normal flush, an immediate opt-out with a retried revocation, an
opt-in that uploads nothing before confirmation, adopting a `409` conflict, and
the restrictive attribution header. Speech session transitions that require audio
hardware remain a simulator/device check.

A Linux environment has no Xcode, Apple SDK, Swift compiler, or simulator. A
successful Node run or a syntax check there does not establish that the iOS
target compiles. Use the CI workflow or a Mac for the app.

## Smoke checks

Use your own, public-domain, or appropriately licensed text. These checks cover
the course-demo path after setup.

1. Import a TXT file, a reflowable EPUB, and a digital PDF. Scroll to a later
   paragraph, quit Margen, and reopen the document. Check that the reader
   resumes there.
2. While a long import is running, open the first available text, cancel, and
   resume from **Biblioteca**. Confirm that chapter/page order and paragraph IDs
   stay stable.
3. Open a scanned PDF. Use the bounded OCR action on a small page group,
   preview, save, and reopen. Confirm that pages still unread are clearly
   listed and no other pages were processed.
4. Use **Escuchar** on one displayed block with the backend stopped and choose
   **Voz del iPhone**. Check that a Spanish passage plays and highlights words
   only inside that block. Try an English passage on an iPhone.
5. Choose **Deepgram (nube)** from the same **Escuchar** control. Confirm the
   prompt, wait for audio, and check pause, resume, speed, and stop while
   loading and while playing. Only the playing block is marked.
6. Use **Entender** on a displayed block. Confirm the compact sheet names that
   fragment, that **Pista**, **Claro**, and **Explícalo tú** are near the top,
   and that it expands when you write. Try each option. Verify that generated
   content is labeled, citations match the block, and number changes are
   flagged. Stop the server and check failure and retry. Close the sheet and
   confirm the same fragment and its action are still in place.
7. In pages mode, swipe through a long paragraph and past a window edge.
   Confirm that each display block appears once, the page identity stays stable,
   and the saved parent paragraph is still the anchor. Switch back to scroll
   mode and confirm the reader remains at the same block. Repeat at a large text
   size.
8. Open **Repaso** from the reader for the current section. Then use the
   **Repaso** tab to pick a real document, consent separately, generate three
   questions, answer, and open a source citation. Confirm that going back
   restores the same quiz or result and that the tab's document did not change.
   Repeat from the reader's **Repaso** sheet and confirm **Back** returns to the
   same result there. Reopen the saved attempt offline from the tab.
9. In the reader's bell menu, schedule a local reminder and remove it. On a
   device, verify the notification permission flow and delivery.

For the report, research the native tools that the app uses and include
official references. Core Data and REST are required separately.
[Course context](first-version.md#course-context)
[Cibertec report guide](course-report-guide.md)
[Apple PDFKit](https://developer.apple.com/documentation/pdfkit)
[Apple Vision](https://developer.apple.com/documentation/vision)
[Apple AVFoundation](https://developer.apple.com/documentation/avfoundation)
[Apple UserNotifications](https://developer.apple.com/documentation/usernotifications)
