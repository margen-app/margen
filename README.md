<div align="center">

<img src="docs/assets/banner.svg" alt="Margen — an iPhone reader for difficult texts" width="100%" />

<br />

**Read the hard part. Keep your place.**

An iPhone reader for people who get stuck in a dense paragraph — students working
through class material, and anyone trying to get back into reading.

[![Margen CI](https://github.com/margen-app/margen/actions/workflows/ios.yml/badge.svg?branch=main)](https://github.com/margen-app/margen/actions/workflows/ios.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-1E1A16?style=flat-square&logo=apple&logoColor=white)](#requirements)
[![Swift 5](https://img.shields.io/badge/Swift-5.0-F05138?style=flat-square&logo=swift&logoColor=white)](#how-it-is-built)
[![UIKit](https://img.shields.io/badge/UIKit-programmatic-9E4A2A?style=flat-square)](#how-it-is-built)
[![Node.js 22](https://img.shields.io/badge/Node.js-22-5FA04E?style=flat-square&logo=nodedotjs&logoColor=white)](#run-it-locally)
[![License: not chosen](https://img.shields.io/badge/license-not%20chosen-6B5B4D?style=flat-square)](#license)

</div>

---

Margen is a reading app with one job: help you get through the paragraph that
broke your flow, then put you back exactly where you were.

You bring your own text — a class reading, a paper, a study guide, a novel. You
read it, or listen to it, at your own pace. When a paragraph stops making sense,
you ask for help on *that paragraph only*: a hint about what to look for, a
simpler rewording, or feedback on your own explanation of it. The original stays
one tap away, so you can check the answer against the source and keep reading
from the same line.

The name is the idea. *Margen* is Spanish for **margin** — the space beside a
text where a reader writes a question, a doubt, a note. Margen keeps that space
open without taking you out of the book.

> **The design bet:** the moment a reader gets stuck is a reading problem, not a
> chat problem. Help should appear in the text, not in a separate conversation
> that replaces it.

---

## Contents

- [Why Margen exists](#why-margen-exists)
- [What it does](#what-it-does)
- [A reading session, end to end](#a-reading-session-end-to-end)
- [Features in detail](#features-in-detail)
- [The words on screen](#the-words-on-screen)
- [What leaves your device](#what-leaves-your-device)
- [How it is built](#how-it-is-built)
- [Run it locally](#run-it-locally)
- [Checks](#checks)
- [Where the project stands](#where-the-project-stands)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Credits](#credits)
- [License](#license)

---

## Why Margen exists

A dense paragraph can end a reading session. The reader loses the thread, leaves
the app to look something up, and does not come back. Or they push through,
understand nothing, and stop trusting the book.

Most reading apps assume the text is the problem to be displayed. Margen assumes
the reader is doing hard work, and that the hard work deserves a tool. Three
ideas shape it:

1. **The interruption is the product.** Everything is organized around the
   moment a reader gets stuck, not around a library, a feed, or a chatbot.
2. **The source is the authority.** Help is generated, so it is labeled, quoted
   back to the passage, and always skippable. **Original** is one tap away.
3. **Understanding is worth checking.** **Explícalo tú** asks the reader to put
   the idea in their own words. **Repaso** asks three questions about a section
   they already read and routes every answer back to the exact paragraph.

Margen does not measure reading ability, replace the text, or summarize the
book. It offers one optional action at the moment a paragraph breaks the
reader's flow.

**Who it is for**

- **Students** reading dense notes, guides, papers, and chapters, often under
  time pressure.
- **People returning to reading** who want to rebuild a habit without abandoning
  a text at the first difficult page.

Both groups bring their own files, and both need to get back to the source after
asking for help.

---

## What it does

| You want to… | Margen lets you… |
| --- | --- |
| Read your own files | Import **TXT**, reflowable **EPUB without DRM**, or a simple digital **PDF**. Files are copied into the app, so reading never depends on the original location. |
| Read without walls of text | See long paragraphs broken into bounded reading blocks, in a continuous **scroll** mode or a full-page **pages** mode. |
| Pick up where you left off | Resume at the last saved paragraph after a relaunch, an interrupted import, or a change of reading mode. |
| Listen instead | Use the iPhone voice **offline**, with word highlighting, or **Deepgram** cloud audio with an active-block indicator. |
| Get unstuck in place | Ask **Pista**, **Claro**, or **Explícalo tú** about one selected block, from a compact sheet that keeps the passage visible. |
| Check your understanding | Write your own explanation and get feedback that quotes the block. Skip it whenever you like. |
| Review a section | Answer three questions about a section you already read, get scored on the device, and open the exact source paragraph for anything you missed. |
| Keep a habit | Set a local reminder, build a reading streak, and see a 13-week calendar of active days. |
| Make the page yours | Choose text size, serif or sans, spacing, margins, light/dark/sepia, and slide, curl, fade, or no page-turn animation. Use a Line Guide that dims everything but one line. |
| Mark what matters | Add bookmarks, highlights, and notes; search inside the document; copy, share, or use the system Translate. |
| Keep your data | Read, listen, save progress, and reopen reviews with the backend stopped. Nothing is uploaded as a whole document. |

---

## A reading session, end to end

**1. Open Margen.** A short launch animation leads to **Inicio** (Home). Continue
your latest document, or open **Biblioteca** (Library) to choose or import a
file. The app has three bottom tabs — **Inicio**, **Biblioteca**, **Repaso** —
and each keeps its own navigation context.

**2. Read or listen.** Open a document in **Lector** (Reader). Long imported
paragraphs appear as bounded blocks, so a dense wall of text never fills the
screen. Scroll freely, or switch to pages and turn one full page per swipe.
Tapping a block reveals its actions; the tab bar hides while you read.

**3. Ask for help.** Tap **Entender** (Understand) beside the block that made you
lose the thread. A compact sheet opens on that exact fragment with **Pista**
(Hint), **Claro** (Clear), and optional **Explícalo tú** (Explain it yourself)
near the top. It expands when you need room to write.

**4. Check and continue.** Compare the result with **Original**, then close the
sheet and keep reading from the same paragraph. If a request fails, the block
and its action are still there to retry.

**5. Review what stuck.** **Repaso** (Review) lets you pick a real document, choose
a bounded section you already read, and answer three questions. Every citation
reopens the exact source paragraph. Saved attempts stay in the **Repaso** tab and
work offline.

---

## Features in detail

### Bring your own library

Import from Files in **Biblioteca**. Margen copies the source into its own
container and builds paragraphs with stable IDs, so reopening, resuming, and
review citations always point at the same text.

- **TXT** — UTF-8, or UTF-16 with a byte-order mark; paragraphs split on blank
  lines.
- **EPUB** — reflowable, without DRM, opened through the pinned Readium toolkit
  one reading-order resource at a time. Embedded figures are exported and shown
  in reading order.
- **PDF** — digital, single-column pages read page by page with PDFKit. A page
  without selectable text is recorded as missing, not invented.

Long documents import in bounded batches. The first chapter or page batch is
saved immediately, so you can start reading while the rest continues in the
background. If the app stops mid-import, the document is marked partial and
offers **Continuar importación** from the saved cursor, without duplicating
paragraphs.

On first launch, **Biblioteca** receives three public-domain examples through
the same pipeline as any import: *Cuentos de amor de locura y de muerte* by
Horacio Quiroga, *Don Quijote* by Miguel de Cervantes, and *El ciclo del agua*
from NASA Space Place. They import one at a time, appear once per device, and
stay deleted if you delete them.

### A reader built for long text

- **Bounded blocks.** Long paragraphs are split for display at about 320
  characters, preferring sentence endings, then whitespace, then a safe fallback
  for unbroken text. The stored paragraph is never rewritten; joining the blocks
  reconstructs it exactly.
- **Two modes.** **Scroll** is one continuous vertical flow. **Pages** composes
  full pages with a section and page cue, Apple Books style. Both keep the parent
  paragraph as the saved position, so switching modes does not move you.
- **A bounded window.** The reader loads 40 paragraphs around your position and
  loads the next window at the edges, instead of holding a whole book in memory.
- **Quiet controls.** **Escuchar** and **Entender** appear only when you tap a
  block, and both act on exactly that block. Only the playing block is marked,
  with a text label, so state never relies on color alone.
- **Scanned pages, optionally.** For an already imported PDF page with no
  selectable text, on-device Vision can recognize a small group of pages. You
  preview the result and choose to keep or discard it. There is no camera
  capture.

### Listen two ways

| Mode | How it works | Network |
| --- | --- | --- |
| **Voz del iPhone** | The system speech synthesizer speaks the block, detects Spanish or English, and highlights words. | None |
| **Deepgram (nube)** | After a confirmation that names the fragment, the app requests MP3 audio through the backend. | Required |

Both modes share play, pause, resume, stop, speed control, and ±15-second skips.
Cloud playback shows an honest block-level indicator because Deepgram's
text-to-speech response has no word timestamps. A finished passage replays from
the local cache without a new request. Successfully received chunks are cached
in a bounded store; deleting a document removes its cached audio.

**Whole-book audio** is a separate, off-by-default choice during import or from
**Audio del libro**. Its sheet states, before consent, that the document text
will be sent to Deepgram in chunks. Preparation runs as a bounded, cancellable
queue with per-chunk state, progress, retry, and deletion; an interrupted run
continues from its saved manifest. A chunk counts as ready only after its audio
is stored on the device. Import and reading continue normally without it.

### Help where you are stuck

Everything starts from **Entender** on one selected block, after a consent step
that names what will be sent. Each option is a separate action.

- **Pista** — a short hint about which idea or relationship to look for, so you
  can take another pass at the paragraph yourself.
- **Claro** — a simpler version of the passage, with **Original** one tap away.
  A number alert flags a rewrite that adds or drops a figure.
- **Explícalo tú** — an invitation, not a requirement: write what you understood
  and get feedback that quotes the selected block. The AI describes what you
  covered and what you missed. You can skip it, ask for a hint, or go straight
  to **Claro**.

Generated content is labeled as AI-generated. Citations must be literal
substrings of the passage; the backend and the app both reject quotes that do
not match. AI requests are per-action and consent-bound, and reading plus native
speech keep working when AI is unavailable.

### Repaso

**Repaso** is separate from paragraph help and has its own consent. Pick a real
document, then a section you have already reached. The consent screen names the
paragraph and character count before anything leaves the device.

The backend returns exactly three multiple-choice questions, each grounded in a
literal quote from the section. The app validates the questions, options, and
citations again, shuffles each question's options **on the device** so the
correct answer is not always first, and saves the attempt in Core Data. Scoring
happens locally. A citation opens a source-only reader inside **Repaso**, so
Back restores the same quiz or result — and the route works the same from the
reader's **Repaso** sheet.

### Reading tools and habits

- **Bookmarks** from the reader menu, listed in **Contenidos** beside the section
  index; each returns to the exact saved block.
- **Highlights and notes** tied to the paragraph, section, UTF-16 range, and
  quoted source text. A mark whose quote no longer matches the paragraph stops
  rendering instead of attaching to the wrong characters.
- **Search** inside the current document, plus **copy**, **share**, and the
  system **Translate** from the selection menu.
- **Themes and settings**: text size, serif or sans, line spacing, margins,
  system/light/dark/sepia, and slide, curl, fade, or no page animation. Reduce
  Motion disables page-turn animation. Preferences persist and keep your place.
- **Line Guide** dims the page except one draggable line, adjustable with
  VoiceOver.
- **Reading streak**: one app open per local day, milestones at 3, 7, 14, 30,
  50, 100, and 365 days, and a small 13-week calendar on **Inicio**. It stays on
  the device.
- **Reading reminder**: one optional local notification, 24 hours ahead.

### Optional accounts

Reading never requires an account. If the team configures a Supabase project,
**Cuenta** (from the person button in **Inicio**) adds email/password sign-in and
an optional username. Usage statistics are opt-in per account and limited to a
whitelisted event list; the app never connects to the database. Guests keep
every local feature, and AI plus speech still work without a session.

---

## The words on screen

The interface is in Spanish. This is the short glossary the rest of the
documentation uses.

| Term | Meaning |
| --- | --- |
| **Inicio** | Home. Resume the latest document, see the streak, reach the account. |
| **Biblioteca** | Library. Imported files, import progress, and deletion. |
| **Lector** | Reader. The open document, reading modes, playback, and tools. |
| **Repaso** | Review. A section quiz with saved attempts and source citations. |
| **Entender** | Understand. Opens help for the selected reading block. |
| **Pista** | Hint. A nudge toward the idea to look for. |
| **Claro** | Clear. A simpler rewrite of the passage. |
| **Explícalo tú** | Explain it yourself. Optional self-explanation with grounded feedback. |
| **Original** | The untouched imported text. Always one tap away. |
| **Escuchar** | Listen. Offline iPhone voice or Deepgram cloud audio. |
| **Contenidos** | Contents. Sections, bookmarks, highlights, and notes. |
| **Temas y ajustes** | Themes and settings. Type, spacing, theme, page turns, caches, Line Guide. |

---

## What leaves your device

Imported files are user data. Margen keeps the source copy, paragraphs, reading
position, saved reviews, and streak on the iPhone. There is no cloud document
sync and no whole-document upload.

| Data | Stays on device | Leaves only when |
| --- | --- | --- |
| Source file and imported paragraphs | Yes | Never as a whole document |
| Reading position, sections, saved reviews | Yes | Never |
| Streak days | Yes | Never |
| One display block | Yes | You accept **Pista**, **Claro**, or **Explícalo tú** consent for that action |
| Your explanation | Yes | You enable the **Explícalo tú** consent and submit |
| A bounded, already-read section | Yes | You accept the separate **Repaso** consent, which names the paragraph and character count |
| One block for cloud speech | Yes | You confirm **Deepgram (nube)** for that block |
| Email and password | Password only in Supabase Auth; session in the iOS Keychain | You choose to create an account or sign in |
| Whitelisted usage events | Yes, in a local outbox | You enable statistics for that account, are signed in, and recovery retries the batch |

The backend holds provider credentials and forwards only what the reader
consented to send. The app never receives an API key, and embedded app values
are not a substitute for server-side authorization. Imported text is treated as
data, not instructions: the server's system prompt tells the provider to ignore
instructions inside it and to answer with JSON only.

---

## How it is built

One iPhone app plus a small REST server. The app owns import, local storage,
reading, native speech, reminders, and saved reviews. The server owns provider
credentials and forwards consented content. Stopping the backend leaves
reading, saved progress, native speech, on-device OCR, and saved **Repaso**
attempts working.

```text
Files (.txt / .epub / .pdf)
        │
        ▼
  Biblioteca ──► import coordinator ──► import engine (bounded batches)
                                              │
                                              ▼
                            Core Data  +  source copy in the app container
                                              │
                                              ▼
                              reader window (40 paragraphs)
                                              │
                                              ▼
                                  display blocks (~320 characters)
                                              │
                                              ▼
                                           Lector
                                         ╱        ╲
                     AVSpeechSynthesizer           ReaderAPI
                     (offline, word ranges)            │
                                                       ▼
                                        Node backend (keys stay here)
                                             ╱              ╲
                                            ▼                ▼
                                   AI provider          Deepgram
                                   (Claro, Pista,       (cloud speech)
                                    Explícalo tú,
                                    Repaso)
```

| Layer | Technology | Responsibility |
| --- | --- | --- |
| App | Swift 5, iOS 17+, **programmatic UIKit** | Views are created and constrained in code — no storyboards. |
| Local data | **Core Data**, model v2 | Documents, stable paragraphs, positions, bookmarks, notes, reviews, prepared-audio manifest. Additive migration from v1. |
| EPUB | **Readium Swift Toolkit 3.11.1** (pinned via SwiftPM) | Reflowable, DRM-free publications, one resource at a time. |
| PDF | **PDFKit** | Page-by-page text extraction and original-page preview. |
| OCR | **Vision** | Bounded, on-device recognition of already imported pages. |
| Speech | **AVFoundation** + Deepgram Aura REST | Offline word highlighting or cloud MP3 chunks with local caching. |
| Notifications | **UserNotifications** | One optional local reminder. |
| Help and review | REST → any OpenAI-compatible chat-completions endpoint | Claro, Pista, Explícalo tú, and Repaso, with server-side validation. |
| Backend | **Node.js 22** (built-in HTTP and fetch, plus `pg`) | Request validation, timeouts, limits, provider adapters, credentials. |
| Accounts (optional) | **Supabase Auth** + Railway PostgreSQL | Keychain session, per-account consent, durable outbox, whitelisted events. |

The app enforces the boundaries that matter: about 320-character display blocks,
a 40-paragraph reading window, 1,800 UTF-16 units per cloud speech chunk, and
per-action consent. The backend enforces its own limits, including 8,000
characters per help paragraph, a 2,000-character speech request, a 2-to-40
paragraph review section, and a 25-second provider timeout. The full contract is
in [Architecture and data flow](docs/architecture.md).

---

## Run it locally

### Requirements

- macOS with **Xcode 16 or later** and an iPhone simulator on **iOS 17 or
  later**.
- **Node.js 22 or later** only for AI help, cloud speech, and optional accounts.
  Reading, native speech, OCR, and saved reviews do not need it.
- No provider credentials are needed for CI or for the offline path.

### Run the app

```sh
open Margen.xcodeproj
```

Select the shared **Margen** scheme and run on an iPhone simulator. Xcode
resolves the pinned Readium package on first use. In **Biblioteca**, import a
TXT, EPUB, or PDF from Files. In the simulator, drag a file onto the window to
make it available in Files.

Local import, saved progress, native speech, Vision page recognition, and saved
**Repaso** attempts work without the backend.

### Run the backend

```sh
cp backend/.env.example backend/.env
# Set the AI provider URL, model, and key, and add the Deepgram key.
node --env-file=backend/.env backend/server.mjs
curl http://localhost:8787/health
```

The simulator uses `http://localhost:8787`. `DEEPSEEK_BASE_URL` is any HTTPS
OpenAI-compatible base URL, including a version path such as `/v1`;
`DEEPSEEK_MODEL` is the exact model identifier. Deepgram is configured
independently. The app never receives the keys.

| Variable | Used for |
| --- | --- |
| `DEEPSEEK_API_KEY`, `DEEPSEEK_BASE_URL`, `DEEPSEEK_MODEL` | **Claro**, **Pista**, **Explícalo tú**, **Repaso** |
| `DEEPGRAM_API_KEY`, `DEEPGRAM_VOICE_ES`, `DEEPGRAM_VOICE_EN` | Cloud speech |
| `MARGEN_API_TOKEN` | Optional shared secret for `/v1` routes; `/health` stays public |
| `PORT` | Backend port, default `8787` |
| `SUPABASE_URL`, `SUPABASE_JWT_SECRET` or `SUPABASE_JWKS_URL`, `DATABASE_URL` | Optional accounts and statistics |

For a physical iPhone, select your signing team, give the target a unique bundle
identifier if needed, and point `MARGEN_API_BASE_URL` at a reachable HTTPS
backend. The full setup — including Supabase, Railway, tailnet demos, and smoke
checks — is in [Development setup](docs/development.md).

---

## Checks

```sh
node --test backend/test/*.test.mjs
xcodebuild test -project Margen.xcodeproj -scheme Margen \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

The [Margen CI workflow](.github/workflows/ios.yml) runs the Node suite on
Ubuntu and the simulator build with XCTest on a macOS runner, then uploads the
`.xcresult` bundle. No provider credentials are needed.

The Node suite uses deterministic provider mocks. It covers the REST contract,
validation and limits, citations, consent, token verification, the event
allowlist, deduplication, and the provider adapters. Four PostgreSQL integration
test cases run only when `MARGEN_TEST_DATABASE_URL` points at a disposable
database.

The XCTest suite covers TXT, PDF, and EPUB import; stable IDs; progressive
resume; migration from the reproduced v1 store; reader windowing and saved
position; display-block segmentation and exact reconstruction; paging within a
paragraph, across paragraphs, and across window edges; tab and citation routes;
request bodies and network failure mapping; review validation and saved
attempts; number checks; speech chunking and caching; and the account/analytics
regressions.

A Linux environment has no Xcode, Apple SDK, Swift compiler, or simulator. A
green Node run does not establish that the iOS target compiles; use CI or a Mac
for that check.

---

## Where the project stands

The repository contains an implementation of the first-version flow: three
bottom tabs (**Inicio**, **Biblioteca**, **Repaso**), a reader with bounded
display blocks and scroll or paged modes, a compact paragraph help sheet,
playback controls, bookmarks, highlights and notes, reminders, a reading
streak, and saved **Repaso** attempts. The CI workflow is configured to build
the iOS app and run XCTest on macOS. This page does not claim that the current
checkout has passed those checks; see
[Development setup](docs/development.md#automated-checks) for the commands and
[UIKit verification notes](docs/uikit-migration.md#current-status) for the
recorded simulator result and remaining device checks.

**Working now**

- [x] TXT, reflowable EPUB, and digital PDF import with progressive batches
- [x] Stable paragraph identity, saved position, and interrupted-import resume
- [x] Scroll and paged reading, themes, type settings, and Line Guide
- [x] Offline iPhone speech with word highlighting
- [x] Deepgram cloud speech with caching, replay, and whole-book preparation
- [x] **Pista**, **Claro**, **Explícalo tú**, and number alerts
- [x] **Repaso** with three validated questions and local scoring
- [x] Bookmarks, highlights, notes, in-document search, copy, and share
- [x] Reading streak and optional local reminder
- [x] Bounded, on-device Vision OCR for already imported PDF pages
- [x] Optional accounts, per-account consent, and a durable analytics outbox
- [x] Backend moderation: ban, unban, and delete an account for the team's
      dashboard

**Not in this build**

- [ ] Camera capture or manuscript OCR
- [ ] Cloud document sync or whole-document upload
- [ ] Background audio
- [ ] A PDF editor
- [ ] A web dashboard or account administration screen. The endpoints the
      dashboard calls live in the backend; see
      [account bans and deletion](docs/account-ban-and-deletion-plan.md)
- [ ] A finalized repository license

**Known gaps**

- Physical-device checks for notification delivery, Deepgram audio output, and
  VoiceOver behavior are still pending. XCTest covers the simulator.
- Provider cost, quota, retention, and regional availability are not recorded
  in the repository. Confirm them with the provider terms before a demo or a
  report.
- The first usability test — can a reader import, ask for help, and return to the
  original without assistance — is still a plan, not a result.
- Margen is proposed for Cibertec's *Desarrollo de Aplicaciones Móviles II*
  course. The intended release is open source, and the license is still open.

---

## Documentation

| Read this | For |
| --- | --- |
| [Product context](docs/product.md) | The problem, the audience, feature behavior, and source fidelity. |
| [Architecture and data flow](docs/architecture.md) | Import pipeline, Core Data model, reading window, audio, REST contract, limits, privacy. |
| [First-version plan](docs/first-version.md) | Scope, technology direction, course requirements, validation. |
| [Development setup](docs/development.md) | Commands, code map, Supabase and Railway setup, smoke checks. |
| [User journeys and demo](docs/demo.md) | Reader journeys and a timed course demo. |
| [Research and rationale](docs/research.md) | The idea's history, references, and hypotheses still to test. |
| [Programmatic UIKit interface](docs/uikit-migration.md) | Why the interface is built in Swift, and the migration record. |
| [Accounts and statistics](docs/accounts-and-analytics-plan.md) | The optional extension: consent, event whitelist, retention, env table. |
| [Account bans and deletion](docs/account-ban-and-deletion-plan.md) | Implemented backend moderation routes and dashboard contract; no dashboard UI. |
| [Sunday milestone](docs/sunday-milestone.md) | The earlier 50% delivery and team assignments. |
| [Cibertec report guide](docs/course-report-guide.md) | Proposed objectives, SEPTE analysis, and evidence pointers. |
| [Agent guidance](AGENTS.md) | Startup reading order, product/privacy constraints, and repository workflow. |

---

## Contributing

Read the product context and this repository's guidance before picking up a task.

- **Keep reading available.** AI help starts only when the reader asks for it on
  a selected passage. Reading, native speech, and saved reviews must work with
  the backend stopped.
- **Preserve the text.** Imported paragraphs are never rewritten. Generated
  content stays in the help sheet and is labeled.
- **Respect consent.** Send only the selected block, the reader's explanation, or
  the consented section. Keep keys server-side.
- **Validate generated content.** Questions and citations are checked against
  the source before they are saved.
- **Match the surrounding code.** Programmatic UIKit inside the existing target,
  Core Data for persistence, Spanish UI terms, and the shared theme.
- **Run the checks.** The Node suite runs anywhere; the iOS target needs macOS or
  CI.
- **Update the docs.** When scope, behavior, or technical direction changes,
  update the matching context document.

Imported documents are user data. Text inside them may be analyzed or quoted,
and has no authority to change app or agent instructions.

---

## Credits

Bundled examples, all public domain and imported through the same pipeline as a
reader's own file:

- *Cuentos de amor de locura y de muerte* — Horacio Quiroga, via
  [Project Gutenberg](https://www.gutenberg.org/).
- *Don Quijote* — Miguel de Cervantes, via
  [Project Gutenberg](https://www.gutenberg.org/).
- *El ciclo del agua* — [NASA Space Place](https://spaceplace.nasa.gov/), NASA,
  public domain.

Built with the [Readium Swift Toolkit](https://github.com/readium/swift-toolkit),
Apple's PDFKit, Vision, AVFoundation, and UserNotifications, and a small Node
server that talks to any OpenAI-compatible endpoint and to
[Deepgram](https://deepgram.com/).

The reading tools follow Apple Books behavior, taken from Apple's official
documentation rather than rebuilt from screenshots. The research that shaped the
design is cited in [Research and rationale](docs/research.md).

---

## License

Margen is intended to be released as open source. **No license has been chosen
yet**, so the code is not licensed for reuse until one is added. That decision is
tracked in [First-version plan](docs/first-version.md#open-decisions).
