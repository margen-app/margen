# First-version plan

This page records the product and course plan, not a release guarantee. The
repository now contains much of the described iOS flow, including the reader,
paragraph help, speech, and **Repaso**; check the code and
[development checks](development.md#automated-checks) for the current
implementation and verification evidence. Items in **Open decisions** remain
unresolved until the team records a decision.

The first version demonstrates a complete reading session with the reader's own
text. The design includes three bottom tabs—**Inicio**, **Biblioteca**, and
**Repaso**—plus **Lector** and the **Ayuda del fragmento** sheet with
**Explícalo tú**, **Pista**, and **Claro**. A short launch animation leads into
**Inicio**. The supported inputs are TXT, reflowable EPUB without DRM, and simple
digital PDFs. Scanned PDF pages are an optional, bounded, on-device addition.
See the [Sunday milestone](sunday-milestone.md) for the earlier 50% delivery.

## Design handoff

Use the clickable prototype in `prototype/index.html` as the navigation and
state reference. The Xcode baseline implements the same flow: launch, **Inicio**,
**Biblioteca**, **Lector**, paragraph help, and **Repaso**. The prototype
remains a design artifact, not the product.

The course requires UIKit. The team plans to move stable layouts to
[Storyboards](../refactorizacion/README.md) while keeping dynamic rendering
in Swift. Inicio, Biblioteca, Cuenta, and Mi Repaso already use storyboard
scenes. Main defines tabs and navigation controllers. The UIKit page records
the integration baseline's simulator build and XCTest result; use the current
[development checks](development.md#automated-checks) to verify another
checkout. [Programmatic UIKit interface](uikit-migration.md)

- Prototype two paths with the same sample document. For a new reader, open
  **Inicio**, go to **Biblioteca**, import a document, and read it. For a
  returning reader, open **Inicio** and resume directly in **Lector**.
- Mirror the prototype's three bottom tabs with separate native navigation
  stacks. Opening **Biblioteca** from **Inicio** switches tabs; opening or
  resuming a document hides the tab bar in **Lector**; going back returns to the
  tab that opened it.
- Share the launch motion as a short reference with its start and end states,
  timing, and any assets needed for implementation. Show a static alternative
  for Reduce Motion. Let the reader continue as soon as **Inicio** is ready.
- Show paragraph help from consent through loading to the generated result,
  switching back to **Original**, and retrying a failed request. Include
  optional **Pista** and **Explícalo tú** in the sheet. The sheet opens for one
  displayed reading block, so help and audio use exactly that block. Present it
  as a compact sheet with a visible grabber that expands when a choice or the
  explanation editor needs room; at accessibility text sizes it opens expanded.
- Split large imported paragraphs into bounded display blocks that favor
  sentence breaks, then whitespace, with a safe fallback for unbroken text.
  Joining the blocks must reconstruct the original paragraph exactly; the
  stored paragraph and saved position are never rewritten.
- Let the reader move like a book: the default **scroll** mode is one
  continuous vertical scroll that loads the existing bounded window at its
  edges, and the optional **pages** mode composes full pages for horizontal
  swipes, Apple Books style, with a section and page cue. Both keep the parent
  paragraph as the saved, section, and Repaso anchor. Per-block **Escuchar**
  and **Entender** stay hidden until the reader taps a block.
- Keep **Repaso** in its own tab, separate from paragraph help: it has its own
  section consent, three questions, local scoring, and saved attempts. It offers
  the most recently read document or a document picker. Opening a citation
  pushes a source-only **Lector** inside **Repaso**, and going back restores the
  same quiz or result. The **Repaso** sheet opened from the reader uses the same
  citation route, so it also returns to the same result.

## Course context

Margen is a proposal for Desarrollo de Aplicaciones Móviles II at Cibertec,
Peru. The course project brief (§4 and §8.1) requires REST consumption and
Core Data. Full marks for research and innovation require implementing and
researching three native iOS tools. Margen uses PDFKit for import, AVFoundation
for speech playback, and `UserNotifications` for optional local reminders.
The Xcode submission uses Core Data for persistence.

The course plan targets 50% in week 5 and 100% in week 7. The report includes
direct and indirect beneficiaries, at least two SMART objectives, and a SEPTE
analysis with at least three of the rubric's five variables (social, economic,
political, technological, and ecological). For Margen, investigate reading
habits (social), reader and speech costs (economic), and speech and AI
availability (technological), with sources cited in footnotes. The three- to
five-minute demo accompanies the group presentation.

Weekly progress submissions begin in week 3. The brief calls for at least six
progress submissions, three before the graded progress review and three before
the final presentation. The final grade weights the report at 60% and the
presentation at 40%.

Use A4 with Arial 11, single spacing, 3 cm top and bottom margins, and 2.5 cm
side margins. The report allows up to three conclusions and three
recommendations. Record authorship and follow the instructor's approval
requirements for any reused material.

## Build sequence

The reading path comes first; each kind of help follows once the reader can
reliably return to the original.

1. Import TXT, reflowable EPUB, and digital PDF; preserve the source file,
   stable paragraph identity, and saved position.
2. Add read-aloud with Deepgram or the iPhone voice, pause/resume, speed, and
   truthful paragraph or word highlighting.
3. Connect **Claro**, **Pista**, and **Explícalo tú** to the REST endpoint, with
   per-action consent and a way back to **Original**.
4. Add the local reading reminder and **Repaso** over a reader-selected section.
5. Test with representative files, deterministic provider mocks, and a small
   group of readers.

The build excludes camera capture and OCR with the camera, a book catalog, cloud
sync, whole-document summaries, a PDF editor, manuscript OCR, background audio,
and visual polish. Scanned PDF OCR is limited to small groups of already
imported pages and is always optional. EPUB must be reflowable and without DRM.
See the [product context](product.md) for the purpose and scope of each feature.

The approved extension adds optional accounts with Supabase Auth and opt-in,
structured usage statistics that travel from the app to the Node backend and
into Railway PostgreSQL. It does not add a web dashboard, account
administration, or cloud document sync to this repository.
[Plan de cuentas y estadísticas](accounts-and-analytics-plan.md)

## Proposed implementation

The iPhone app handles import, persistence, and speech locally. Paragraph help
uses a REST service.

| Area | Direction |
| --- | --- |
| App | Swift for iPhone, iOS 17 or later, with UIKit and an incremental migration to Storyboards. The core flow has no Family Controls dependency. |
| Local data | Core Data for imported documents, sections, paragraphs, reading position, saved **Repaso** attempts, bookmarks, highlights and notes, and the prepared-audio manifest. The schema migrates additively from the v1 and v2 stores; old records stay readable. Reader appearance preferences live in `UserDefaults`. |
| EPUB | Readium Swift Toolkit 3.11.1 (pinned, SwiftPM), reflowable without DRM. Chapters are imported one reading-order resource at a time. |
| PDF import | PDFKit page by page for digital PDFs. Pages without selectable text are tracked; optional Vision OCR handles a bounded group on the device. Bookmarks for a PDF point at the source page, and **Ver página del PDF** shows the original page; extracted text does not claim persistent in-page text ranges. |
| Speech | Deepgram Aura through REST with `AVAudioPlayer`, active-block indication, and sentence-aware chunks of the consented passage. Successful chunks are cached locally in two stores under one cache root, keyed by a digest of the chunk text, language, encoding, and cache schema, with no raw text in cache metadata. Passage-replay audio is a bounded store that evicts its least-recently-used entries; a chunk counts as ready only after its cache file is written, and a cleared cache returns its manifest record to pending. A finished passage replays from the cache without a new request. Offline speech uses `AVSpeechSynthesizer` with word-range highlighting. Whole-book audio is a separate, per-document opt-in with a bounded, cancellable queue; preparation chunks go through the same display-block chunking as passage playback, so a prepared book's passages hit the cache, a paused or interrupted run continues from its persisted manifest with an explicit **Continuar**, and the queue stores prepared chunks in their own store that the passage-replay bound never evicts, so even a book larger than that bound prepares once, in finite order. Prepared audio stays on the device until the reader deletes the prepared audio or its document, clears the audio cache from settings, or a storage write fails (the failed chunk is reported and retried only on request); deleting a document removes its prepared and on-demand chunks from both stores. |
| Reading tools | Bookmarks, highlights, and notes persist against the document, paragraph, section, UTF-16 range, and quoted source text. Copy and share pass exactly the selected characters through the system APIs; search runs inside the current document only; translation stays in the system selection menu, so no new paid service is added. |
| Notifications | `UserNotifications` for the optional local reading reminder. |
| AI help | Swift app → project REST backend → any configured OpenAI-compatible chat-completions endpoint serving a DeepSeek model. Keep the URL, model, and key on the server. |
| Review | **Repaso** sends only the chosen, already-read section after its own consent; the app validates the returned questions and citations before saving, shuffles each question's options on the device so the correct answer is not always first, and scores locally. |
| Accounts | Optional Supabase Auth email/password sign-in and sign-up with an optional username. The session lives in the iOS Keychain; guests keep local reading. |
| Usage statistics | Opt-in, whitelisted events go from the app to the Node backend and then to Railway PostgreSQL. The backend verifies the Supabase token, consent, event shape, and deduplication; the app never connects to the database. |

The data model keeps source paragraphs distinct from generated help and saved
review attempts. Document and paragraph IDs are stable across reopening and
resuming an interrupted import. Generated **Claro**, **Pista**, and
**Explícalo tú** text stays in the help sheet; the source paragraph is never
overwritten. Display-block segmentation is presentation-only: block IDs combine
the parent paragraph UUID with a range or index, and no schema change is needed
to read a long paragraph in pieces. Bookmarks, highlights, and notes are additive
Core Data entities tied to stable paragraph identity; a mark whose quoted text no
longer matches its paragraph is hidden from the page rather than re-attached to
different characters.

For paragraph help, the request contains the selected reading block, and the
explanation the reader chooses to submit when applicable. Each mode is a
separate, consent-bound action.
Explain that the text goes to an external service and get consent before
sending it. Treat the selected text as document content throughout the request.
Check that quoted text appears in the block and flag changed or missing
numbers in rewrites. AI feedback and rewrites can still change the meaning.
Keep reading and native speech available during AI outages, with a retry path
for failed help requests.

## Validation

Use your own, public-domain, or appropriately licensed texts for the demo.
The end-to-end and usability checks are the proposed week 7 targets.

- **Automated checks.** Run `node --test backend/test/*.test.mjs` for the REST
  contract with deterministic provider mocks. Build and run XCTest on an iOS
  simulator with `xcodebuild test -project Margen.xcodeproj -scheme Margen
  -destination 'platform=iOS Simulator,name=iPhone 16'`; the GitHub Actions
  workflow `Margen CI` also runs both. Upload the `.xcresult` bundle. Focused
  XCTest suites cover the Repaso option shuffle, the local speech cache and
  sentence-aware chunking, bookmarks and annotations persistence, the
  prepared-audio manifest, and migration from a v2 store.
- **Technical smoke test.** Import TXT, reflowable EPUB, and a digital PDF;
  save and restore progress after relaunch; verify speech highlighting in
  Spanish and English; complete one real REST request when credentials are
  available. Repeat reading and native playback offline.
- **Long-file check.** Open a long EPUB and a roughly 200-page digital PDF on an
  iPhone. Record time to the first readable batch, memory during import, and
  OCR time per page. Jump through the table of contents, cancel OCR, and reopen
  at the saved position.
- **Usability test.** The proposal targets at least four of five participants
  importing a text, requesting help, and returning to the original without
  assistance. Observe which help options they use and whether feedback matches
  the original.

## Open decisions

Track these decisions here as the team confirms them. The Sunday document
records proposed roles and the demo plan.

- Confirm course approval, the delivery schedule, and whether the native tools
  and backend satisfy the course rubric.
- Choose a backend host for a device demo after reviewing access, cost, quotas,
  and how submitted text is handled. Provider credentials remain server-side.
- Confirm the final project name and choose a repository license.
- Run the usability test and decide whether **Repaso** should stay in the first
  release after readers try it.
