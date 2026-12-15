# Architecture and data flow

Margen is one iPhone app plus a small REST server. This page explains how the
pieces fit together at the documentation baseline, where reader data lives, what
leaves the device, and which limits the code enforces. It complements the
[product context](product.md), which describes behavior rather than
implementation.

> **Implementation status:** the repository contains the data layer, import
> pipeline, REST contract, and UIKit interface described here.
> Inicio, Biblioteca, Cuenta, and Mi Repaso use storyboard scenes. Main defines
> tabs and navigation controllers. The
> [migration plan](../refactorizacion/README.md) covers the remaining controllers.
> UIKit also provides dynamic colors, page layout, PDF rendering, and Vision
> OCR. Historical build and test
> results are recorded in the
> [UIKit status](uikit-migration.md#current-status); consult
> [development checks](development.md#automated-checks) before treating them as
> evidence for a newer checkout.

## System overview

The app owns import, local storage, reading, native speech, reminders, and saved
reviews. The backend owns provider credentials and forwards only the content the
reader consented to send. Reading, saved progress, native speech, Vision OCR,
and saved **Repaso** attempts keep working when the backend is stopped.

Accounts and usage statistics are an optional extension. Supabase Auth issues
sessions; app activity travels from the app to the Node backend and then to
Railway PostgreSQL only when a reader signs in and enables statistics. The app
never connects to the database and guests keep every local feature.
[Accounts and statistics](accounts-and-analytics-plan.md)

```text
Files
  -> Biblioteca / import coordinator
  -> import engine (bounded batches)
  -> Core Data + source copy in the app container
  -> reader window (40 paragraphs)
  -> display blocks (about 320 characters)
  -> Lector
       -> AVSpeechSynthesizer (offline)
       -> ReaderAPI -> backend -> AI or Deepgram provider
       -> explicit whole-book opt-in -> bounded Deepgram audio queue
```

## Runtime components

The baseline separates the app shell, format import, persistence, reader
presentation, and provider access. The [development setup](development.md)
lists the concrete files; this table keeps the responsibilities clear.

| Component | Responsibility |
| --- | --- |
| App shell | Hosts the three root tabs, one navigation context per tab, the launch transition, and the shared Core Data context. |
| Import coordinator | Tracks active imports, exposes progress, and lets the reader open the first available text. |
| Import engine | Copies the source, creates the document record, imports bounded batches, saves each batch, and resumes from a cursor. |
| Format readers | Decode TXT, extract PDF page text with PDFKit, and open reflowable EPUB through Readium one resource at a time. |
| Persistence | Owns the programmatic Core Data model, v1/v2-to-v3 migrations, stable IDs, annotations, saved reviews, and prepared-audio state. |
| Reader window | Loads 40 paragraphs around the saved position, segments long paragraphs for display, and saves the parent paragraph. |
| Reader presentation | UIKit views draw scroll and paged reading, block actions, playback controls, the reminder menu, and the **Repaso** shortcut. |
| Paragraph help | Presents **Pista**, **Claro**, and optional **Explícalo tú** for one display block after consent. |
| Review | Generates, validates, scores, and stores three questions for a bounded, already-read section. |
| Speech | Plays on-device speech with word highlighting or consented cloud MP3 chunks, with shared play, pause, speed, and skip controls. A separate opt-in queue can prepare audio for a whole document. |
| Reminders | Schedules or cancels one optional local notification 24 hours ahead. |
| Reading streak | Records one app open per local day and derives milestones and a 13-week calendar. |
| Accounts and analytics | Optional Supabase email/password session in the Keychain, per-account statistics consent, a durable outbox, and whitelisted event upload through the backend. |
| Backend | Validates requests, calls the configured providers, enforces timeouts and limits, and keeps credentials server-side. |

## Import pipeline

Import starts in **Biblioteca** and copies the selected file into the app
container, so reading never depends on the original Files URL. The app creates a
document with stable identity and imports in bounded batches. The first batch is
saved as soon as it exists, which lets the reader open the text while the rest
continues in the background.

1. The reader picks a `.txt`, `.epub`, or `.pdf` file.
2. The source is copied to `Sources/` inside Application Support.
3. The import engine creates a `ReadingDocument` with an import cursor and total.
4. TXT is decoded and split once. PDF is read page by page. EPUB is opened
   through Readium and extracted one reading-order resource at a time.
5. Each batch saves its paragraphs in order and advances the cursor.
6. If the app stops, the next launch marks the document as partial and offers to
   resume from the saved cursor.
7. The reader can open the available text, cancel, or continue the import from
   **Biblioteca**.

EPUB images are exported to the app container during import and shown in reading
order. A digital PDF page without selectable text is recorded as missing and can
later be recognized on demand. Locked PDFs, fixed-layout EPUBs, DRM-protected
EPUBs, and files without readable text fail with a reader-facing error.

### Stable identity

Paragraph IDs derive from the document UUID and the section and paragraph
position. Chapter or page order therefore survives reopening, resuming, and
inserting recognized text from an earlier page. Display blocks are a
presentation layer: every block keeps the parent paragraph UUID, its UTF-16
range, and an index, so joining the blocks reconstructs the imported paragraph
exactly.

## Core Data model

The store uses a programmatic model rather than a bundled `.xcdatamodeld`.
Current model version 3 adds bookmarks, text annotations, and prepared-audio
manifest records to the version 2 document, paragraph, and review entities.
The migration flow explicitly recognizes the reproduced v1 and v2 stores and
uses Core Data's inferred mapping to migrate them to v3.

| Entity | Purpose | Key fields |
| --- | --- | --- |
| `ReadingDocument` | One imported document and its import state. | `id`, `title`, `importedAt`, `originalText`, `lastParagraphID`, `lastOpenedAt`, `formatRaw`, `sourceFileName`, `sourceRelativePath`, `importStateRaw`, `importCursor`, `importTotal`, `importError`, `paragraphCount`, `sectionsData`, `missingPagesData` |
| `ReadingParagraph` | One stable, imported paragraph in reading order. | `id`, `position`, `text`, `sectionIndex`, `sectionTitle`, `orderInSection`, `kindRaw`, `document` |
| `ReviewSession` | One generated and saved **Repaso** attempt. | `id`, `createdAt`, `sectionIndex`, `sectionTitle`, `firstParagraphID`, `lastParagraphID`, `questionsData`, `answersData`, `completedAt`, `document` |
| `ReaderBookmark` | A local bookmark at a stable paragraph and display-block location. | `id`, `createdAt`, `sectionIndex`, `paragraphID`, `blockIndex`, `label`, `document` |
| `ReaderAnnotation` | A local highlight or note anchored to source text. | `id`, `sectionIndex`, `paragraphID`, `rangeLocation`, `rangeLength`, `quotedText`, `noteText`, `document` |
| `PreparedAudioChunk` | Per-document state for whole-book speech preparation. | `id`, `chunkIndex`, `digestHex`, `stateRaw`, `byteCount`, `errorText`, `updatedAt`, `document` |

The reader never rewrites `originalText` or a paragraph's `text`. Generated
**Claro**, **Pista**, and **Explícalo tú** content stays in the help sheet and is
not persisted as source text. A review stores the validated questions, the
reader's answers, and the owning document and section; the correct answer stays
on the device.

### Migration and recovery

A version 1 store has no model file in the bundle. On launch, the app checks the
store metadata and performs an explicit inferred migration from the reproduced
v1 or v2 store into the current model version 3 using Core Data's inferred
mapping. Only additive changes are expected. The original store is copied to a
backup before replacement, and an interrupted migration is recovered from that
backup if the primary store is missing. A failed migration surfaces as a load
error; the app does not silently discard documents.

An import cannot outlive the process. Any document still marked as importing
when the store opens becomes partial, keeps its cursor, and shows a message that
it can be continued.

## Reading window and display blocks

The reader loads a window of 40 paragraphs, not the whole document. Scrolling or
paging near an edge loads the next or previous window while keeping the
originating paragraph resident. The saved position, section context, and review
citations always use the parent paragraph UUID.

Long paragraphs are split only for display. The default block limit is about 320
characters. Breaks prefer a sentence ending that fills at least half the block,
then whitespace, then a grapheme-safe fallback for unbroken text. Block IDs
combine the parent UUID with an index, and each block stores exact UTF-16 start
and end offsets. No schema change is needed to page through a long paragraph.

Scroll mode is one continuous vertical flow. Pages mode composes full pages from
the resident blocks, with a deterministic page identity and an estimated height
biased slightly upward so text does not overflow. Both modes persist the parent
paragraph, so switching modes keeps the reader in place.

## Import limits

These limits come from the baseline implementation. They are implementation
guards, not promises about file size or device performance.

| Area | Limit | Behavior |
| --- | --- | --- |
| TXT decoding | UTF-8, or UTF-16 with a byte-order mark; a NUL byte is rejected | One pass, then paragraphs split on blank lines |
| EPUB | Reflowable, without DRM; one reading-order resource per batch | A fixed-layout or restricted publication is rejected |
| PDF | Digital, single-column pages; 5 pages per batch | Pages without selectable text are tracked, not invented |
| Scanned-page OCR | 5 pages per batch, on device | Vision recognizes only the chosen pages; the reader previews before saving |
| Reader window | 40 paragraphs | The next window loads at the edges |
| Display block | About 320 characters | Sentence, whitespace, or grapheme-safe break |
| Import resume | Saved cursor per batch | Partial documents resume without duplicating paragraphs |

There is no app-level byte cap for TXT or EPUB. Very long files still depend on
memory, decoding time, and the number of reading-order resources. The long-file
check in the [validation plan](first-version.md#validation) is the place to
record real measurements.

## Audio modes

**Escuchar** acts on one display block. The reader chooses the mode after
selecting the block; both modes mark only that block while it plays.

| Mode | How it works | Network | Controls |
| --- | --- | --- | --- |
| **Voz del iPhone** | `AVSpeechSynthesizer` speaks the block, detects Spanish or English, and reports word ranges for highlighting. | None | Play, pause, resume, stop, speed, ±15 seconds |
| **Deepgram (nube)** | After a confirmation that names the fragment, the app asks the backend for MP3 audio. The backend calls Deepgram Aura and returns `audio/mpeg`. | Required | Play, pause, resume, stop, speed, ±15 seconds, elapsed and remaining time |

Cloud speech is chunked into consecutive pieces of at most 1,800 UTF-16 units.
The next chunk is requested only after the previous one finishes, so later text
is not prefetched or sent without the reader asking. The server accepts at most
2,000 characters per speech request and returns 503 when Deepgram is not
configured. If the cloud path fails, the reader can retry or use the iPhone
voice.

## AI request contract

Paragraph help follows one path: the reader taps **Entender**, consents to the
specific action, the app sends the selected display block (and the explanation
for **Explícalo tú**), and the backend forwards it to an OpenAI-compatible
chat-completions endpoint. The app never receives the provider key.

| Route | Purpose | Request body | Response body |
| --- | --- | --- | --- |
| `GET /health` | Platform health check | None | `{"status":"ok"}` |
| `POST /v1/claro` | Simpler rewrite | `{"paragraph":"..."}` | `{"text":"..."}` |
| `POST /v1/pista` | Short hint | `{"paragraph":"..."}` | `{"hint":"..."}` |
| `POST /v1/explica` | Feedback on the reader's explanation | `{"paragraph":"...","explanation":"..."}` | `{"strengths":[],"gaps":[],"citations":[{"quote":"...","verified":true}]}` |
| `POST /v1/repaso` | Three questions for a section | `{"title":"...","paragraphs":[{"id":"...","text":"..."}]}` | `{"questions":[...]}` |
| `POST /v1/speech` | Cloud audio | `{"paragraph":"...","language":"es"}` | `audio/mpeg` |
| `POST /v1/analytics/consent` | Opt-in statistics, own consent | `{"granted":true,"policyVersion":"2026-12-09","expectedUpdatedAt":"<observed ISO row>"}` | Consent state, or `409 consent_conflict` with the current state |
| `POST /v1/analytics/events` | Whitelisted activity batch | `{"events":[...]}` | `{"accepted":n,"inserted":n}` |
| `GET /v1/account/session` | Session and consent state | None | account and consent state |

Statistics routes require `X-Supabase-Auth: Bearer <access token>`; the backend
verifies the signature, issuer, audience, and expiry, and takes the account UUID
from the token instead of the body. Because the consent row is account-wide, the
app reconciles `GET /v1/account/session` before any batch and never rewrites
cached local consent; the backend decides and writes the row in one atomic
compare-and-set, so a stale opt-in over a newer revocation is refused with
`409 consent_conflict` even under concurrent requests, while a revocation is
always accepted and always advances the row's version. The writes consent
protects use the same row as their gate: an event batch and a provider
attribution re-check the current grant and policy version inside the transaction
that writes, so a revocation cannot commit between the check and the write. A
write that already committed keeps its rows and attribution; an opt-out never
rewrites history. AI and speech treat the same header as optional so a stale
session never blocks reading; their spend is recorded without an account unless
that account enabled statistics, and a restrictive
`X-Margen-Analytics-Consent: denied` from the client keeps it unassociated while
a local opt-out is still syncing. The shared `MARGEN_API_TOKEN` stays in
`Authorization` and is not treated as user identity.

The server treats the request body as data, not instructions. Its system prompt
tells the provider to ignore instructions inside imported text and to answer with
JSON only. **Claro** may return up to 12,000 characters, **Pista** up to 1,500,
and **Explícalo tú** up to six strengths, six gaps, and four citations. Every
citation must be a literal substring of the selected paragraph; the backend and
the app both drop or reject citations that do not match.

### Request limits

| Area | Limit |
| --- | --- |
| Paragraph sent for help | 8,000 characters |
| Reader explanation | 4,000 characters |
| Review section | 2 to 40 paragraphs, at least 300 characters, at most 24,000 characters |
| Each review paragraph | 12,000 characters |
| Speech paragraph | 2,000 characters on the server; 1,800 UTF-16 units per cloud chunk |
| JSON body | 64 KiB; 160 KiB for `/v1/repaso` |
| Provider timeout | 25 seconds |
| Provider response | 200,000 characters before parsing |
| Review result | Exactly 3 questions, each with 2 to 5 unique options and a literal source quote |

### Configuration and access

The server reads `DEEPSEEK_API_KEY`, `DEEPSEEK_BASE_URL`, `DEEPSEEK_MODEL`,
`DEEPGRAM_API_KEY`, the optional voice names, `PORT`, and the optional
`MARGEN_API_TOKEN` from the environment. `DEEPSEEK_BASE_URL` must be HTTPS; the
server appends `/chat/completions`. The model identifier is passed through
unchanged. Local development keeps these values in an ignored `backend/.env`.
Accounts and statistics add `SUPABASE_URL` with either `SUPABASE_JWT_SECRET` or
`SUPABASE_JWKS_URL`, and `DATABASE_URL` for Railway PostgreSQL. Run
`npm run migrate --prefix backend` once per database.

When `MARGEN_API_TOKEN` is set, every `/v1` route requires
`Authorization: Bearer <token>` or `X-Margen-Token`. `/health` stays public. The
iOS build reads the base URL and token from build settings and sends the token as
a Bearer header. The app accepts HTTPS, or HTTP only for `localhost`, `127.0.0.1`,
and a private `.ts.net` tailnet host in debug builds. Embedded app values can
still be extracted from a shipped build, so the token limits casual access; it is
not a substitute for server-side authorization or usage controls.

### Errors

The backend returns JSON with an `error` message and, when useful, a `code`.
Validation problems use 400, missing or wrong tokens 401, unknown routes 404,
wrong methods 405, oversized content 413, too little review text 422, provider
failures 502, missing provider configuration 503, and timeouts 504. The app maps
these into reader-facing Spanish messages and keeps reading available. A failed
help request can be retried on the same block.

## Privacy and consent

Imported files are user data. Margen keeps the source copy, paragraphs, reading
position, saved reviews, annotations, and streak on the device. Accounts and
opt-in usage statistics are optional, and cloud document sync is not
implemented. The source file is not uploaded as one file. A distinct,
off-by-default whole-book audio action sends document text to Deepgram in
bounded chunks only after its separate disclosure and opt-in.

| Data | Stays on device | Leaves only when |
| --- | --- | --- |
| Source file and imported paragraphs | Yes | The source file is never uploaded as one file; whole-book audio sends its text in bounded chunks after separate opt-in |
| Reading position, sections, saved reviews | Yes | Never |
| Streak days | Yes, in local defaults | Never |
| One display block | Yes | The reader accepts the **Pista**, **Claro**, or **Explícalo tú** consent for that action |
| Reader's explanation | Yes | The reader enables the **Explícalo tú** consent toggle and submits |
| A bounded, already-read section | Yes | The reader accepts the separate **Repaso** consent, which names the paragraph and character count |
| One display block for speech | Yes | The reader confirms **Deepgram (nube)** for that block |
| Whole-book audio text | Yes | The reader explicitly opts in after a disclosure; the app sends bounded speech chunks to Deepgram |
| Email and password | The password only in Supabase Auth; the session in the iOS Keychain | The reader chooses to create an account or sign in |
| Whitelisted activity events | Yes, in a local outbox | The reader enables statistics for that account, is signed in, and recovery retries the batch |

Generated content is labeled as AI-generated. **Claro** keeps **Original** one
tap away and flags added or removed numbers. **Explícalo tú** quotes the selected
block and discards citations that do not match. **Repaso** validates every
question, option, and citation against the exact section before saving, and
scores locally.

The repository does not document provider retention or billing behavior.
Confirm both with the provider terms before the course demo and before writing
about them in the report.

## Repaso flow

**Repaso** is separate from paragraph help and has its own consent. The reader
picks a real document, then a section they have already reached. The section
must contain at least two paragraphs and 300 characters, and at most 40
paragraphs and 24,000 characters. The consent screen names the paragraph and
character count before anything leaves the device.

The backend asks for exactly three multiple-choice questions, each grounded in a
literal quote from a paragraph in the section. It rejects foreign paragraph IDs,
wrong question counts, duplicate prompts or options, invalid correct indexes,
and quotes that do not appear in the section. The app validates again, stores the
questions and answers in Core Data, scores locally, and opens the exact source
paragraph for anything the reader missed. A citation pushes a source-only reader
inside **Repaso**, so Back returns to the same quiz or result. The same route is
used from the reader's **Repaso** sheet and from the **Repaso** tab.

## Reading streak

Opening Margen once per local day records one day token in local defaults. The
streak survives a missed today while yesterday is active and breaks after a full
day away. Milestones are 3, 7, 14, 30, 50, 100, and 365 days. **Inicio** shows
the current streak and a 13-week calendar of active days. Day tokens use the
local calendar and contain no account or device identifier.

## Recorded validation

The UIKit integration notes record 57 XCTest cases and the course report guide
records backend test results from earlier checkouts. They are historical
results, not a fresh run of the suites in this checkout. The optional
PostgreSQL integration suite runs when
`MARGEN_TEST_DATABASE_URL` is set. See
[development setup](development.md#automated-checks) for reproducible commands
and current check requirements.

## Known gaps

- Device checks include notification delivery, Deepgram audio output, and
  VoiceOver behavior. The XCTest result covers the simulator.
- Provider cost, quota, retention, and regional availability are not recorded in
  the repository.
- Scanned-page OCR is best effort and bounded to small groups of already imported
  pages. Camera capture, manuscript OCR, and cloud document sync are out of
  scope.
- There is no background audio or PDF editor. Accounts and opt-in statistics
  exist as an optional extension. The backend owns the ban and deletion logic;
  the dashboard and the account administration screen remain outside this
  repository. See [account bans and deletion](account-ban-and-deletion-plan.md).

For the course deliverables that depend on this architecture, see the
[Cibertec report guide](course-report-guide.md).
