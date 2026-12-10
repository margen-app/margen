# Programmatic UIKit interface

The course instructor requires UIKit, and the team builds the Margen interface
with programmatic UIKit. This page records that decision, the UIKit foundation
already in the repository, the behavior the interface must preserve, and the
verification evidence available from the integration baseline.

> **Status:** the interface technology is programmatic UIKit: views are created
> and constrained in Swift code inside the existing iPhone target. The
> integration baseline records a simulator build and 57 passing XCTest cases.
> This is a historical result, not a fresh verification of every change in the
> current repository. Physical-device smoke checks are pending.

## Decision

Margen presents its screens with programmatic UIKit: views are created and
constrained in code, inside the existing iPhone target and shared scheme. Swift
remains the language, and the decision changes the presentation layer, not the
product behavior, Core Data model, import pipeline, or REST contract.

The reason is the course requirement, not a claim that UIKit is technically
better for this app. The interface must keep the reading, consent, review, and
offline paths that the [product context](product.md) and
[first-version plan](first-version.md) describe.

## UIKit foundation

The iPhone target uses Swift 5 and an iOS 17 deployment target. UIKit appears in
the repository where the app needs system colors, text layout, image rendering,
PDF display, and Vision OCR. The Xcode project pins Readium Swift Toolkit 3.11.1
for EPUB. The integration record ties 57 passing XCTest cases to commit
`757fb11931fd72b63ac1312c9cea821696f979e5` and an iPhone 17 Pro simulator with
iOS 26.3. The Xcode version for that run is not recorded. Older notes mention
31 passing backend tests but do not identify the tested commit or environment;
do not use that count as delivery evidence. Verify later repository changes
separately.

| File | UIKit use |
| --- | --- |
| [`AppTheme.swift`](../Margen/App/AppTheme.swift) | Builds dynamic `UIColor` variants for the accent and reading paper, including dark mode and increased contrast. |
| [`ReaderPageLayout.swift`](../Margen/Views/ReaderPageLayout.swift) | Uses UIKit geometry and font metrics to estimate page heights for the paged reader. |
| [`ScannedPageOCR.swift`](../Margen/Data/ScannedPageOCR.swift) | Renders PDF pages to images and runs Vision text recognition on the device. |
| [`ReaderBlockViews.swift`](../Margen/Views/ReaderBlockViews.swift) | Loads exported EPUB images through UIKit image APIs. |
| [`PDFSupportControllers.swift`](../Margen/Views/PDFSupportControllers.swift) | Wraps PDF page rendering for the reader and OCR preview. |

This evidence shows the UIKit foundation in the repository. It does not show
that the full interface is complete or verified.

## Interface layers

Each layer has a UIKit responsibility and behavior that must not change.

| Layer | UIKit responsibility | Must stay the same |
| --- | --- | --- |
| App shell and tabs | UIKit containers host the tab roots, one navigation controller per tab, and the launch transition. | Three root destinations, one independent navigation context per tab, and the launch transition into **Inicio**. |
| Library and import | UIKit lists, file picking, progress, deletion confirmation, and resume actions. | Supported formats, progressive import, stable paragraph identity, and partial-import recovery. |
| Reader | UIKit text presentation draws the scroll flow, page composition, and block actions. | Saved parent paragraph, bounded blocks, scroll and pages modes, per-block actions, and section cue. |
| Paragraph help | A UIKit sheet holds the compact and expanded states and the explanation editor. | One selected block, compact and expanded states, per-action consent, **Original** return, labels, retry. |
| **Repaso** | UIKit screens present the quiz, the saved attempts, and the citation reader. | Separate consent, bounded section, three questions, local scoring, exact citation return. |
| Speech and reminders | UIKit controls call the existing services. | Native speech offline, Deepgram consent and chunking, active-block marking, reminder permission flow. |
| Streak | UIKit card and calendar presentation. | One local day token per open, milestones, no account identifier. |
| Core Data | No change. | Entities, migration, stable IDs, saved reviews. |
| Import engine | No change. | TXT, EPUB, PDF, OCR limits, cursor resume. |
| REST client and backend | No change. | Routes, payload limits, consent boundaries, error mapping, server-side keys. |

The UIKit work is a presentation change. A change to the data model or the REST
contract needs its own review and documentation update.

## Behavior contract

The interface is complete only when these behaviors hold. They are the short
list to check in review and in the demo.

1. **Inicio**, **Biblioteca**, and **Repaso** remain the three root tabs, and
   each keeps its own navigation context.
2. Opening a document hides the tab bar; Back returns to the tab that opened it.
3. The saved position is the parent paragraph, not a display block. Long
   paragraphs can still be split for display and reconstructed exactly.
4. Scroll and pages modes both work, remember the choice, and keep the same
   position when switching.
5. **Escuchar** and **Entender** stay hidden until the reader taps a block and
   act on exactly that block.
6. **Pista**, **Claro**, and **Explícalo tú** each ask for consent, label
   generated text, and keep **Original** available. **Explícalo tú** stays
   optional.
7. Cloud speech asks before sending a block; native speech works offline.
8. **Repaso** has its own consent, validates the returned questions and
   citations, scores locally, and returns to the same result from a citation.
9. Dynamic Type, VoiceOver labels and hints, Reduce Motion, and non-color state
   cues remain in place. The active block and playback state use text as well as
   color.
10. Import, reopen, offline reading, saved reviews, and the streak still work
    after the interface change.

## Implementation stages

The code branch may split the work differently. Treat these stages as review
checkpoints, not as class names or a promised file layout.

| Stage | Scope | Status |
| --- | --- | --- |
| 1 | UIKit app shell, three tab roots, launch transition, shared theme | Integrated |
| 2 | **Inicio**, **Biblioteca**, import progress, deletion, streak card | Integrated |
| 3 | Reader window, display blocks, scroll and pages presentation, saved position | Integrated |
| 4 | Block actions, paragraph help sheet, consent, playback controls, reminder menu | Integrated |
| 5 | **Repaso** tab, consent, quiz, saved attempts, citation reader | Integrated |
| 6 | Accessibility pass, Dynamic Type, VoiceOver, Reduce Motion, dark mode | Device verification pending |
| 7 | Full build, XCTest, simulator and device smoke checks, documentation reconciliation | Integration-baseline build and XCTest passed; device checks pending; verify newer checkouts separately |

## Programmatic constraints

Build views in code, use Auto Layout or safe-area and stack-based layout, and
keep the existing target and scheme. Storyboards and XIBs are not the source of
truth for this interface unless the team revisits the decision.

Keep the app at iOS 17 or later and avoid adding a UI dependency. UIKit code can
reuse the existing view models, services, and Core Data objects. When a view
helper is replaced, preserve the behavior it provided, such as persisted reader
mode, shared theme values, and state observation.

## Verification plan

Passing backend tests does not verify the interface. Run these checks on the
merged implementation and record the commit, Xcode version, and simulator or
device.

| Check | Action | Evidence |
| --- | --- | --- |
| Build | `xcodebuild -resolvePackageDependencies` and a simulator build of the shared **Margen** scheme. | Build log. |
| Automated tests | `xcodebuild test` with the repository command in the [development setup](development.md). | `.xcresult` bundle and pass count. |
| Backend contract | `node --test backend/test/*.test.mjs`. | Four PostgreSQL integration test cases run only when `MARGEN_TEST_DATABASE_URL` is set. No backend result is claimed for the current checkout; record the commit and Node version when you run it. |
| Reader path | Import TXT, EPUB, and PDF; scroll, page, reopen, and restore position. | Screenshots or recording. |
| Help path | Consent, **Pista**, **Claro**, **Original**, **Explícalo tú**, failure and retry. | Screenshots and notes. |
| Speech | Native word highlighting offline and cloud speech with consent. | Device recording; cloud audio needs a key. |
| **Repaso** | Consent, three questions, local score, citation return, saved attempt offline. | Screenshots and saved attempt. |
| Accessibility | Dynamic Type at a large size, VoiceOver on the three tabs and reader, Reduce Motion. | Notes and screenshots. |
| Reminder | Permission flow and delivery on a physical iPhone. | Device note. |

The [smoke checks](development.md#smoke-checks) remain the source of truth for
the end-to-end path.

## Keeping documentation current

Update these pages from the implementation and recorded check output whenever
the interface or its verification status changes. Keep historical results tied
to the checkout that produced them.

| Location | What to update |
| --- | --- |
| [README](../README.md) | Keep the implementation summary and known gaps aligned with the repository. |
| [Development setup](development.md) | Update the code map, launch notes, and checks; retain applicable deployment guidance. |
| [First-version plan](first-version.md) | Record changes to scope, technical direction, or decisions. |
| [Architecture](architecture.md) | Update data flow, limits, REST behavior, and privacy details. |
| [User journeys and demo](demo.md) | Re-run changed journeys before presenting them and mark remaining device checks. |
| [Cibertec report guide](course-report-guide.md) | Replace pending evidence only with results tied to a commit and environment. |

Do not remove the historical [Sunday milestone](sunday-milestone.md); it records
the 50% delivery and remains useful context for the report.

## Risks to watch

- **Paged reading.** The page composer depends on deterministic heights and
  stable block identity. A UIKit scroll view must preserve both when the window
  loads or the text size changes.
- **Sheets and keyboards.** The help sheet expands for the explanation editor.
  Check the compact state, the expanded state, the keyboard, and the return
  focus after closing.
- **State restoration.** Tab paths and the reader's parent paragraph must survive
  a relaunch, not only a navigation pop.
- **View-state helpers.** Persisted reader mode, shared theme values, and state
  observation need explicit components in UIKit.
- **Tests tied to presentation.** Keep logic tests framework-agnostic. Add UI
  checks only where the behavior cannot be tested below the view layer.
- **Documentation drift.** Keep the implementation description current, and
  label recorded checks with the checkout or milestone they verify.

## Current status

| Item | Status |
| --- | --- |
| Programmatic UIKit decision | Active for the course delivery |
| Baseline commit recorded | `757fb11931fd72b63ac1312c9cea821696f979e5` |
| Recorded test environment | iPhone 17 Pro simulator, iOS 26.3; Xcode version not recorded |
| UIKit interface implementation | Integrated |
| Simulator build and XCTest | Historical baseline: 57 passed, including reader actions and help content; not a fresh run of the current checkout |
| Device smoke checks | Pending |
