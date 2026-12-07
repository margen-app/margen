# User journeys and demo

This page turns the [product context](product.md) into the paths a teammate can
walk through in the app and the script for the course demo. The journeys describe
the baseline behavior; run them on a simulator or device before presenting them.
Checks that still need a Mac or physical iPhone are marked in the
[development setup](development.md).

## Intended readers

Margen is for two overlapping groups. Students work through dense class notes,
study guides, papers, and chapters, often under time pressure. People returning
to reading want to rebuild a habit without abandoning a text at the first hard
paragraph. Both groups bring their own files, and both need to get back to the
source after asking for help.

The product does not measure reading ability or replace the text. It offers one
optional action at the moment a paragraph breaks the reader's flow.

## Journey 1: from a file to reading

A new reader starts with an empty library and imports a document.

1. Open Margen. A short launch transition leads to **Inicio**.
2. Open **Biblioteca** and tap **Importar**.
3. Pick a UTF-8 TXT file, a reflowable EPUB without DRM, or a digital PDF. Drag
   a file onto the simulator first if it is not already in Files.
4. Watch the import progress. The first chapter or page batch becomes available
   before the rest finishes, so the reader can tap **Abrir ahora**.
5. Read the available text. The reader shows bounded blocks instead of a wall of
   text, and **Lector** hides the tab bar.
6. Quit and reopen the document. The reader returns to the saved paragraph.

If an import is interrupted, **Biblioteca** shows the document as partial and
offers **Continuar importación**. Paragraph order and identity stay stable.

## Journey 2: stuck on a paragraph

The help path starts from the reader, not from a separate chat screen.

1. Tap a reading block. **Escuchar** and **Entender** appear for that block.
2. Tap **Entender**. A compact sheet names the exact fragment.
3. Choose **Pista** for a hint about what to look for, or **Claro** for a simpler
   rewrite. Either choice asks for consent before sending the fragment.
4. In **Claro**, compare **Original** and **Claro**. If a number changed, the
   app shows a number alert so the reader can check the meaning.
5. Optional: open **Explícalo tú**, write an explanation, enable the consent
   toggle, and submit. Feedback lists what was covered and what was missed, with
   quotes from the block.
6. Close the sheet or return to **Original**. Reading continues from the same
   fragment.

If the server is stopped or a provider fails, the sheet shows an error and a
retry action. Reading, saved progress, and native speech remain available.
Generated text is labeled, and citations that do not match the block are
discarded.

## Journey 3: listen instead of read

The reader chooses the voice for one block.

1. Tap a block and choose **Escuchar**.
2. Choose **Voz del iPhone** to listen offline. Words highlight inside that block
   only, and the player offers play, pause, stop, speed, and ±15 seconds.
3. Choose **Deepgram (nube)** to use the cloud voice. A confirmation names the
   fragment before it is sent.
4. While cloud audio loads or plays, only the active block is marked. The player
   shows elapsed and remaining time for the block.

Native speech works with the backend stopped. Cloud speech needs the backend and
a configured Deepgram key; the server rejects more than 2,000 characters and the
app chunks longer blocks into consecutive requests. If cloud speech fails, retry
or switch to the iPhone voice.

## Journey 4: review a section

**Repaso** checks what the reader kept from a section they already read. It is
separate from paragraph help and has its own consent.

1. Open **Repaso** from the tab or from the reader's **Repaso** action.
2. Pick a real document, then a section at or before the furthest paragraph
   reached.
3. Read the consent summary: paragraph count and character count. Accept it to
   send the bounded section.
4. Answer three multiple-choice questions. The app scores locally and shows the
   result.
5. Open a source citation for anything missed. The app pushes a reader at the
   exact paragraph; Back restores the same quiz or result.
6. Reopen the saved attempt later, including offline.

The app validates every question, option, and quote against the exact section
before saving. A review never links outside its document and section.

## Journey 5: return tomorrow

Margen keeps the habit visible without accounts or cloud data.

1. Open the app once a day. **Inicio** shows the current streak and a 13-week
   calendar of active days.
2. Reach a milestone (3, 7, 14, 30, 50, 100, or 365 days) and dismiss the
   celebration.
3. Schedule a local reminder from the reader's bell menu to return in 24 hours.
4. Resume the latest document from **Inicio**, even after a relaunch.

The streak uses local day tokens and contains no account or device identifier.

## Three-to-five-minute demo

Use your own, public-domain, or appropriately licensed text. Prepare one short
TXT, one reflowable EPUB, and one digital PDF; a long paragraph makes the help
and block behavior easier to show. Start with a clean simulator or delete old
documents so the library is easy to read.

| Time | Action | What the audience sees | Fallback |
| --- | --- | --- | --- |
| 0:00 | Introduce the problem | A dense paragraph interrupts a reading session; Margen keeps the reader in place. | Use a slide with one short quote. |
| 0:20 | Import and open a TXT | **Biblioteca**, progressive import, first text available, bounded blocks. | Open a pre-imported document. |
| 0:50 | Read in scroll, switch to pages, quit and reopen | Continuous reading, full-page swipes, saved position restored. | Stay in scroll mode. |
| 1:20 | Listen with **Voz del iPhone** | Word highlighting inside the block and player controls. | Use a short block. |
| 1:40 | Tap **Entender**, choose **Pista** | Consent, then a hint about what to look for. | Show a prepared screenshot if the provider is down. |
| 2:00 | Choose **Claro**, compare **Original** | Simpler rewrite, source one tap away, number alert if a figure changed. | Use a paragraph with no numbers. |
| 2:40 | Optional **Explícalo tú** | The reader's own explanation and feedback with literal quotes. | Skip it; it is optional by design. |
| 3:10 | Open **Repaso**, accept consent, answer three questions | Bounded section, local scoring, citation back to the exact paragraph. | Open a saved attempt. |
| 4:00 | Stop the backend and keep reading | Native speech and reading still work; a failed help request shows retry. | Say the server is stopped; show the error state. |
| 4:30 | Return to **Inicio** | Latest document and the reading streak with its calendar. | Show the saved state. |

Keep the demo under five minutes by skipping **Explícalo tú** or cloud speech when
time is short. Mention that AI content is generated, that consent is per action,
and that the reader can always return to the original.

## Demo setup checklist

Complete these steps before the presentation.

- Build and run the shared **Margen** scheme on an iPhone simulator with iOS 17 or
  later, or on a signed iPhone.
- Start the backend and check `GET /health`. Confirm **Claro**, **Pista**, and
  **Repaso** with the configured provider if you plan to show them live.
- Confirm the Deepgram key and voice names if you plan to show cloud speech.
- Import the three sample files and read far enough to have a reviewable
  section.
- Check that the saved position survives a relaunch.
- Test the notification permission flow on a device if you plan to show the
  reminder.
- Set a readable text size and test once with Reduce Motion and once with
  VoiceOver if accessibility is part of the presentation.
- Keep secrets out of slides and screen recordings. Do not show `backend/.env`,
  the API token, or provider dashboards.
- Capture screenshots or a short recording for the report before the live demo.

## Evidence to capture

The course report needs evidence, not only a live demonstration. Capture these
items while the demo state is prepared.

| Evidence | When to capture | Use in the report |
| --- | --- | --- |
| Library with imported TXT, EPUB, and PDF | After import | Shows supported formats and progress. |
| Reader in scroll and pages modes | During the reading path | Shows the reading experience and saved position. |
| Paragraph help consent and result | During **Pista** or **Claro** | Shows the REST action and consent. |
| **Explícalo tú** feedback with quotes | Optional | Shows optional self-explanation and grounding. |
| **Repaso** consent, questions, and citation | During the review path | Shows the second consent and source return. |
| Offline reading and native speech | With the backend stopped | Shows graceful degradation. |
| **Inicio** with streak | At the end | Shows the local habit feature. |
| CI or test output | Before delivery | Shows automated evidence. |

Record the build commit and the device or simulator used with the screenshots.
The [Cibertec report guide](course-report-guide.md) maps this evidence to the
report sections.

## Claims to avoid

The demo shows a designed reading flow, not proof that comprehension improves.
Say that the usability test is planned or report its real results only after the
team runs it. Do not claim that AI feedback is always correct, that cloud
providers are private by default, or that the app replaces a teacher or a
reading intervention. The [research and rationale](research.md) lists the
evidence and the open questions.
