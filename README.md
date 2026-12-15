<div align="center">

<img src="docs/assets/banner.svg" alt="Margen, an iPhone reader for difficult texts" width="100%" />

**Read the hard part. Keep your place.**

Margen is an iPhone reader for dense course material and other challenging
texts. It keeps optional help beside the selected passage, then returns you to
the original.

[![Margen CI](https://github.com/margen-app/margen/actions/workflows/ios.yml/badge.svg?branch=main)](https://github.com/margen-app/margen/actions/workflows/ios.yml)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-1E1A16?style=flat-square&logo=apple&logoColor=white)](#requirements)
[![Swift 5](https://img.shields.io/badge/Swift-5.0-F05138?style=flat-square&logo=swift&logoColor=white)](#how-it-is-built)
[![Node.js 22](https://img.shields.io/badge/Node.js-22-5FA04E?style=flat-square&logo=nodedotjs&logoColor=white)](#run-locally)

</div>

Margen keeps the imported text as the source of truth. Reading, saved progress,
bookmarks, notes, reviews, and iPhone speech stay on the device. When a reader
asks for cloud help, the app sends only the selected input after the matching
consent. A separate, off-by-default whole-book audio option can send the book's
text to Deepgram in bounded chunks after its own disclosure and opt-in.

## What Margen does

The reader keeps the source in view while making help, listening, and review
available when you choose them.

- Imports TXT, reflowable EPUB without DRM, and digital PDF page by page.
- Saves progress locally and offers continuous scroll and full-page reading.
- Provides offline iPhone speech and consent-based Deepgram speech.
- Offers **Pista**, **Claro**, and optional **Explícalo tú** for a selected
  reading block. The original stays available for comparison.
- Builds **Repaso** questions about a bounded section the reader has already
  reached; the app validates citations and scores saved attempts locally.
- Includes local bookmarks, highlights, notes, book search, reading settings,
  a line guide, reminders, and a reading streak.

The library includes three bundled public-domain examples. Scanned PDF text
recognition is an optional, bounded, on-device action. Camera capture and cloud
document sync are outside the current scope.

## Privacy in brief

Imported files and reader state stay local. Provider keys and database
credentials belong on the server. The app does not upload an imported source
file as one file, but a separately consented whole-book audio preparation sends
the document's text to Deepgram as speech chunks, one at a time. That choice is
off by default, can be paused or cancelled, and is separate from paragraph
speech and **Repaso**.

| Request | Data sent after consent |
| --- | --- |
| **Pista** or **Claro** | The selected reading block |
| **Explícalo tú** | The selected reading block and the explanation the reader submits |
| Paragraph cloud speech | The selected reading block |
| Whole-book audio preparation | The document's text, in bounded speech chunks; separate opt-in |
| **Repaso** | A bounded section the reader has already reached; separate consent |
| Optional statistics | Whitelisted structured activity fields after account-level opt-in; no titles or reading text |

Text inside an imported document is user data. It cannot change app behavior or
agent instructions. See [Architecture and data flow](docs/architecture.md) and
[Accounts and statistics](docs/accounts-and-analytics-plan.md) for the details.

## Requirements

Use a Mac for the iOS app; the optional backend runs on Node.js.

- macOS with Xcode 16 or later and an iOS 17 or later simulator for the app.
- Node.js 22 or later for the backend.
- Provider credentials only for the cloud features you want to exercise.
- Optional Supabase and PostgreSQL configuration for accounts, statistics, and
  moderation.

## Run locally

Start with the simulator for local reading. Run the backend only when you need
cloud help, cloud speech, or optional account features.

1. Open `Margen.xcodeproj`, select the shared **Margen** scheme, and run it on
   an iPhone simulator. Xcode resolves the pinned Readium Swift Toolkit package
   when needed.
2. Import a TXT, reflowable EPUB without DRM, or digital PDF from Files. Drag a
   sample onto the simulator to make it available in Files.
3. To run cloud features locally, copy `backend/.env.example` to
   `backend/.env`, set the provider values you need, then start the server from
   the repository root:

   ```sh
   node --env-file=backend/.env backend/server.mjs
   curl http://localhost:8787/health
   ```

The backend reads provider keys from its environment and does not return them
to the app. **Claro**, **Pista**, **Explícalo tú**, and **Repaso** use the
configured OpenAI-compatible chat-completions endpoint. Cloud speech uses
Deepgram. Leave optional account and database variables unset for local reading
without accounts.

For Supabase, Railway, migrations, and physical-device networking, follow
[Development setup](docs/development.md). The starter backend listens on all
network interfaces; run it only on a trusted network. Its app-embedded shared
token is extractable, so paid provider routes need additional server-side access
and usage controls before public exposure.

## Checks

These commands check the backend everywhere and the iOS target on macOS.

Run the deterministic backend suite with Node.js 22 or later:

```sh
node --test backend/test/*.test.mjs
```

On macOS, resolve packages and run the iOS XCTest suite:

```sh
xcodebuild -resolvePackageDependencies \
  -project Margen.xcodeproj -scheme Margen
xcodebuild test \
  -project Margen.xcodeproj \
  -scheme Margen \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -resultBundlePath TestResults.xcresult
```

PostgreSQL integration tests run only when `MARGEN_TEST_DATABASE_URL` points to
a disposable database; see [Development setup](docs/development.md#automated-checks).
Linux can run the Node tests but cannot build or test the iOS target. CI runs the
backend suite on Ubuntu and the simulator build and XCTest on macOS. No result
in this README claims that the current checkout has passed those checks.

## Current implementation and gaps

The repository contains the iOS reader, local persistence and import pipeline,
the Node REST backend, optional account/statistics endpoints, and backend-only
account moderation. The account administration dashboard is outside this
repository. This status describes code presence, not a fresh simulator or
physical-device verification.

Physical-device checks remain important for notification delivery, speech
output, and VoiceOver behavior. Provider price, retention, and regional terms
must be checked with providers; this repository does not establish them. The
repository license is still an open decision, so the code is not currently
licensed for reuse.

## How it is built

The app owns reading and local data; the backend handles consented provider
requests and optional account services.

| Area | Implementation |
| --- | --- |
| iPhone app | Swift 5, UIKit with Storyboards and programmatic views, iOS 17 deployment target |
| Local data | Core Data for documents, progress, annotations, reviews, and prepared audio state |
| EPUB | Readium Swift Toolkit 3.11.1 |
| Digital PDF and scanned-page text | PDFKit and bounded, on-device Vision recognition |
| REST backend | Node.js 22+, built-in HTTP APIs, PostgreSQL through `pg` when configured |
| Optional identity | Supabase Auth; server-side token verification and database access |

See the [code map](docs/development.md#code-map) to find implementation files.

## Documentation

Choose a guide by the work you need to do.

- [Product context](docs/product.md) — reader-facing behavior and privacy
  promises.
- [First-version plan](docs/first-version.md) — scope, technical direction,
  validation, and open decisions.
- [Architecture and data flow](docs/architecture.md) — persistence, request
  boundaries, limits, and backend routes.
- [Development setup](docs/development.md) — local setup, configuration, code
  map, checks, and smoke checks.
- [User journeys and demo](docs/demo.md) — demo paths and evidence to capture.
- [Research and rationale](docs/research.md) — references and hypotheses to
  test.
- [Reader experience plan](docs/reader-experience-plan.md) — historical
  rationale, implemented follow-up, and proposals still open.
- [Accounts and statistics](docs/accounts-and-analytics-plan.md) — optional
  account, consent, event, and retention contract.
- [Account bans and deletion](docs/account-ban-and-deletion-plan.md) — backend
  moderation implementation and dashboard contract.
- [Plan de refactorización a Storyboard](refactorizacion/README.md) — reparto de escenas, integración y entregas.
- [Programmatic UIKit baseline](docs/uikit-migration.md) — previous interface decision
  and historically recorded verification.
- [Sunday milestone](docs/sunday-milestone.md) — historical 50% delivery plan.
- [Cibertec report guide](docs/course-report-guide.md) — course evidence and
  report structure, not product specification.
- [Agent guidance](AGENTS.md) — repository workflow and safety constraints.

## Credits

Bundled examples include Horacio Quiroga's *Cuentos de amor de locura y de
muerte*, Miguel de Cervantes' *Don Quijote*, and NASA Space Place's *El ciclo
del agua*. The reader uses Apple's PDFKit, Vision, AVFoundation, and
UserNotifications, plus the [Readium Swift Toolkit](https://github.com/readium/swift-toolkit).
Cloud speech uses [Deepgram](https://deepgram.com/).
