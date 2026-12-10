# Reader experience plan

> **Status:** This file was untracked in the audited checkout and is retained
> with its original rationale. It is not a current implementation backlog.
> The table below compares its historical proposals with code present in this
> checkout. “Implemented” describes source and test coverage, not a fresh device
> verification. Open product choices remain open; this page does not approve
> new scope.

| Topic from the earlier plan | Current repository status |
| --- | --- |
| Randomize **Repaso** answer positions and persist the order | Implemented locally before saving; reopening and scoring use the stored order. |
| Keep reader actions visible and retain PDF source context | Selection actions exist in both reading modes; the original PDF page is available. Device usability remains to be checked. |
| Replay cloud speech and cache audio | Implemented with local passage cache and a separate prepared-audio store. |
| Bookmarks, highlights, notes, search, and reader themes | Implemented locally; see [Product context](product.md). |
| Prepare whole-book Deepgram audio | Implemented as a separate, off-by-default opt-in. Book text is sent to Deepgram in bounded chunks after disclosure. |
| Cloud word-level synchronization | Still unavailable; cloud audio indicates the active block. |
| PDF annotation coordinates on the original page | Not implemented; text annotations do not claim page-coordinate mapping. |
| Device accessibility and usability evidence | Requires current simulator/device checks; do not infer from source presence. |

This page preserves reader feedback, technical rationale, and proposals from an
earlier planning pass. Its implementation descriptions below are historical
and may not match the current checkout. See the [product context](product.md)
and [first-version plan](first-version.md) for current behavior and scope.

## What the current code tells us

The earlier planning pass recorded these observations. Some have since changed:

- Tapping a reading block reveals **Escuchar** and **Entender**. In paged mode
  the actions also appear in the lower reader bar. The two voice choices are
  nested in the **Escuchar** menu.
- On-device speech reports word ranges through `AVSpeechSynthesizer`. Deepgram
  speech marks the active block, but the current audio response has no word
  timing map, so it cannot truthfully highlight each spoken word.
- Cloud passage audio now uses a local cache, and whole-book preparation has a
  separate prepared-audio store. See [Product context](product.md).
- **Repaso** now shuffles options on device before saving a new session; stored
  order is used when reopening and scoring.
- PDF import reads selectable text page by page. The **Ver página del PDF**
  action opens the original page. Extracted text cannot preserve a diagram's
  layout or reliably express the spatial relationship between labels and
  figures.
- EPUB figure display and the two reader modes already exist. The toolbar
  groups secondary actions under an overflow menu.

The remaining distinctions are cloud speech's block-level indicator, device
verification of reader discoverability, and the difference between extracted
PDF text and its designed page.

## Earlier product decisions and current status

These were the earlier decision questions. Their current state is:

1. **Whole-book Deepgram preparation:** implemented as a separate,
   off-by-default, explicit choice. After consent, the document's text is sent
   to Deepgram in bounded chunks. Import and local reading do not depend on
   preparation. The privacy contract is documented in [Product context](product.md)
   and [Architecture and data flow](architecture.md).
2. **Cloud word synchronization:** Text-to-speech (TTS) returns generated
   audio; speech-to-text (STT) transcribes audio back into text. Deepgram's
   documented TTS response is audio, and the reviewed REST documentation does
   not provide word timestamps. Use a block-level active indicator for
   Deepgram in the first pass. Keep truthful
   word-by-word highlighting for the on-device voice. Revisit remote word
   timing only after selecting and validating an alignment source.
3. **PDF annotations:** current annotations use source text anchors. They do
   not claim to map marks to coordinates on the rendered PDF page.
4. **Delivery order:** the earlier sequencing proposal is historical. The
   answer shuffle, local speech cache, and reading tools are present in code;
   consult current source and tests before changing them.

## Recommended reader behavior

The reader should make the first useful action apparent without turning every
paragraph into a row of controls. Tapping a paragraph selects it and reveals
two clearly labeled actions beside it: **Escuchar** and **Entender**. In
scroll and paged modes, put them in the same predictable place and retain their
labels. A short dismissible first-use hint can say “Toca un párrafo para
escucharlo o entenderlo.” Keep the selected paragraph visible when a sheet
opens and when the reader returns.

Keep voice choice inside **Escuchar**, but present the default voice clearly
and remember the last voice choice. While audio is active, keep a player visible
with play or pause, stop, speed, elapsed and remaining time, and a visible
selected-paragraph cue. When audio ends, return the player to a replay-ready
state for that paragraph instead of removing all evidence that audio was
available.

For a PDF, make **Texto extraído** and **Ver página original** easy to
distinguish. The original page remains the authority for diagrams, spatial
labels, and layout. The NASA *El ciclo del agua* sample is a useful regression
document precisely because the first page is diagram-heavy; a confusing
extracted reading order is not by itself proof that PDFKit lost the page image.

For text selection, follow the compact action grouping shown in the supplied
Apple Books images: **Highlight**, **Add Note**, **Translate**, **Search**,
**Copy**, and **Share**. Keep **Entender** available from the selected passage
in Margen. Implement the high-value local actions first: highlight, note,
search within the book, and copy. Add translation and sharing after their
language, privacy, and system-sheet behavior is specified. Notes and highlights
must remain attached to the source passage, survive reflow and relaunch, and
never replace imported text.

Reading settings should be grouped in one **Themes & Settings** sheet:
font size, supported font choices, line spacing and margins, theme, scroll or
page layout, and page-turn style. Keep the existing scroll and paged modes.
Offer page animation only where the chosen renderer can implement it smoothly;
reduce motion must use a non-animated transition. Treat line guide as a later
accessibility enhancement and test it with larger text and VoiceOver before
including it in the first implementation slice.

## Historical implementation proposal

The following sequence records the earlier proposal, not outstanding work. The first three address the
reported bugs and navigation friction; annotations and presentation settings
follow once the reader's source anchors and playback state are reliable.

### 1. Remove the Repaso answer-position bias — implemented

Change the flow so answer order is shuffled locally after the response passes
validation and before a new quiz is saved. Shuffle each question's option-index
array, construct the displayed alternatives from that array, and move
`correctIndex` to the shuffled location of the original correct answer. Persist
the shuffled question with the session so a reopened quiz and its score use
the same order. Remove the prompt instruction that requests the correct option
at index zero. Do not shuffle during result rendering.

Acceptance criteria:

- The same answer remains correct after shuffling and after reopening a saved
  session.
- Answer positions vary across questions and generated sessions; no particular
  position is privileged by the prompt or app code.
- Existing saved attempts keep their stored order and score when reopened.
- Invalid options, answer indices, source paragraphs, and citations continue to
  be rejected before persistence.

Likely touchpoints: `Margen/Data/ReviewModels.swift`,
`Margen/Views/RepasoView.swift`, `backend/app.mjs`, and the existing backend and
iOS test targets.

### 2. Make reading actions and PDF source context obvious — implemented in code

Use one selected-block state model in both display modes. Make the actions
visible immediately after the first paragraph tap, keep the action row's
labels visible at accessibility text sizes, and ensure tapping a control does
not clear the selected block. Retain the same state when the reader changes
between scroll and pages.

Give PDF readers a persistent, clearly named route to the original page.
Visually label extracted text as text from the PDF, and preserve a way back to
the same text position after viewing the page image. Use the PDF sample to
inspect page one (diagram) and page two (prose) independently.

Acceptance criteria:

- A new reader can find **Escuchar** and **Entender** without guessing which
  part of the paragraph to tap twice.
- The actions behave and appear consistently in scroll and paged modes.
- The original PDF page is one obvious action away and opening it does not
  lose the reading position.
- EPUB figures remain in reading order and open in the existing image preview.

Likely touchpoints: `Margen/Views/ReaderViewController.swift`,
`Margen/Views/ReaderBlockViews.swift`, `Margen/Views/ReaderPageLayout.swift`,
and `Margen/Views/PDFSupportControllers.swift`.

### 3. Keep speech available for replay and cache cloud audio — implemented

Separate “playback has ended” from “the reader stopped or changed
passages.”
Keep the selected passage and a replay action visible after natural
completion. An explicit stop or passage change can clear the active session.

For cloud speech, persist completed audio chunks in the app's private local
storage. Derive the cache key from a digest of the exact chunk text, language,
Deepgram model or voice, audio format, and a cache schema version. Do not store
the source text in cache metadata. Playback speed is a local player setting
and does not need a separate audio copy. Reuse cached
chunks for replay and resume; if a chunk is missing, fetch it only after the
reader chooses cloud playback. Keep cache metadata and audio local, enforce a
size limit with least-recently-used eviction, and offer a way to clear cached
audio. Never include API credentials in the app.

Keep on-device speech available offline. Do not label approximate Deepgram
progress as word synchronization: use an active block or sentence-level
indicator for cloud audio until a reliable alignment source is chosen.

Acceptance criteria:

- Finishing audio leaves an obvious replay action for the same passage.
- Replaying a cached cloud passage makes no speech request; clearing the cache
  causes a fresh request after consent.
- Pause, resume, skip, speed changes, interruptions, and switching passages do
  not leave stale highlights or a stuck player.
- Native speech works without network access and continues to highlight the
  spoken word.

Likely touchpoints: `Margen/Services/ParagraphSpeech.swift`,
`Margen/Services/ReaderAPI.swift`, `Margen/Views/ReaderViewController.swift`,
and local persistence/storage.

### 4. Add durable reading position, bookmarks, highlights, and notes — implemented

Treat automatic reading progress and explicit bookmarks as different things:
progress resumes where the reader left off; bookmarks are named or dated
places the reader deliberately wants to return to. Store a stable document ID,
section or page, paragraph ID, and text offset where available. For an
annotation, store the source quote and a range anchored to the source paragraph
so font and theme changes do not move it to unrelated text. Keep notes and
highlights local in the first version.

Start with bookmarks, highlights, and plain-text notes. Add a book-level
annotations list that jumps back to its source. Support edit and delete, and
make an annotation's source text available for verification. Translate, search,
copy, and share can use system or local APIs after the core actions are stable.

Acceptance criteria:

- Bookmarks and annotations survive app relaunch, paragraph reflow, and theme
  changes.
- Opening a bookmark, highlight, or note returns to its own document and
  section.
- Editing or deleting an annotation never changes the imported source.
- Storage migration keeps existing documents, progress, and Repaso sessions.

Likely touchpoints: Core Data model and migration,
`Margen/Data/Persistence.swift`, `Margen/Views/ReaderViewController.swift`,
and new annotation models/views.

### 5. Add reader themes and layout controls — implemented

Build a single settings sheet with text size, font, line spacing, margins,
theme, scroll or page layout, and a supported page-turn transition. Persist the
reader's choices per device and preserve a readable default for each document
format. Keep PDF page layout controls separate where reflow is not possible.

Acceptance criteria:

- Settings remain discoverable from the reader toolbar and update the reading
  view immediately.
- Choices persist across reopening and do not change source text or saved
  anchors.
- Dynamic Type, contrast, VoiceOver labels, and Reduce Motion remain usable.
- Page-turn effects work in the real iOS renderer and degrade gracefully when
  unsupported.

Likely touchpoints: `Margen/App/AppTheme.swift`, reader layout views, and
per-document or per-device preferences.

### 6. Decide whether to prepare whole-book cloud speech at import — implemented

If the team accepts the scope and privacy change above, add a separate import
choice for **Prepare Deepgram audio**. State that the book text will be sent to
Deepgram, identify that this is optional, and allow import to finish without
audio preparation. Do not delay readable import on TTS. Start a cancellable,
bounded queue after import, record per-chunk status locally, and let the reader
listen to ready chunks while later chunks are pending. Failed chunks can retry
without re-sending completed chunks. Keep keys on the Railway/backend service.

Estimate audio size and request count from the extracted text before the reader
opts in. Do not promise word-level highlighting for pre-generated audio. Remove
the local cache when the reader deletes the document or chooses **Delete
prepared audio**. Apply the same consent and deletion behavior to default sample
books; do not silently synthesize them on first launch.

Acceptance criteria:

- No whole-book text leaves the device unless the reader selects the explicit
  preparation option.
- Reader can cancel, retry failed chunks, and read or use on-device speech
  during preparation and network outages.
- Prepared audio remains tied to the document and source paragraph, and deleting
  a document removes its audio cache.
- Product and first-version docs describe the new data flow before release.

## Validation plan

Use representative content, including the three bundled sample documents and
additional long and malformed files. The implementation work should verify:

- Repaso correctness with deterministic provider responses whose correct
  answers originally occupy every index, followed by shuffle, persistence,
  restore, and scoring checks.
- Speech cache hits, misses, interrupted downloads, cancellation, eviction,
  replay after completion, and offline on-device playback.
- Action discovery with a short usability session: readers open a book, select
  a paragraph, listen, ask for help, return, and resume without coaching.
- TXT, EPUB, and PDF anchors after changing font size and reading mode; PDF
  source page and extracted text remain distinguishable.
- Accessibility with VoiceOver, enlarged Dynamic Type, high contrast, and
  Reduce Motion.
- Import and reading of the diagram-heavy *El ciclo del agua* PDF and the EPUB
  with embedded figures, checking original pages and extracted content side by
  side.

Track completion rate for finding paragraph actions, audio replay request
count, correct-answer position distribution, time to first speech, and how
often readers open the original PDF page. These measures will show whether the
reported friction improved without changing source fidelity.

## Research sources

Apple Books is a useful interaction reference for discoverable bookmarks,
contents and search, themes and settings, line guide, and a selection menu.
Reproduce the interaction patterns that fit Margen; do not treat every Apple
Books control as a first-version requirement.

- [Read books in Books on iPhone](
  https://support.apple.com/guide/iphone/read-books-iphc1af7c57/ios) documents
  page navigation, reading position, contents and book search,
  themes and settings, bookmarks, selection actions, and Line Guide.
- [Apple Books Media Overlays](
  https://help.apple.com/itc/booksassetguide/en.lproj/itcf373ff8f8.html)
  explains word-, sentence-, or no-highlight synchronization and the EPUB3
  SMIL mapping between text fragments and audio time ranges.
- [Deepgram TTS text chunking](
  https://developers.deepgram.com/docs/tts-text-chunking.mdx) recommends
  sentence-based chunks for natural speech and discusses sequential
  REST chunk playback to reduce perceived delay.
- [Deepgram TTS encoding](https://developers.deepgram.com/docs/tts-encoding)
  describes the audio returned by REST TTS and response metadata. It does not
  document word-alignment timestamps in that response.
- [Deepgram single text request](
  https://developers.deepgram.com/reference/text-to-speech/speak-request)
  documents the REST request fields, including text, model, encoding, and
  supported speed configuration.

The attached sample-book session records the chosen TXT, PDF, and EPUB
examples and why the NASA PDF's original diagram page matters when judging
extracted text.
