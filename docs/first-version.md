# First-version plan

The first build should demonstrate a complete reading session with the reader's
own text. The proposed screens are a **Library**, a **Reader**, and a
paragraph-help view with **Explícalo tú**, **Pista**, and **Claro**.
See the [Sunday milestone](sunday-milestone.md) for the smaller 50% delivery.

## Build sequence

1. Import a `.txt` file, split it into paragraphs, and save reading position.
2. Add simple digital PDF import and read-aloud with highlighting and speed.
3. Connect **Claro** to the REST endpoint and let readers switch back to the
   original paragraph.
4. Add **Explícalo tú**, hints, and number alerts. Include the optional local
   reading reminder if confirmed for the course build.
5. Test the complete flow with representative files and a small group of readers.

The first version focuses on plain text and simple PDFs with selectable text.
EPUB, scanned PDF OCR, a book catalog, gesture-based text transformations,
advanced voice controls, and timers are outside this build. The section mini
quiz is a proposed extension from the later product discussion.

## Proposed implementation

| Area | Direction |
| --- | --- |
| App | Swift and SwiftUI for iPhone. The core flow has no Family Controls dependency. |
| Local data | Core Data for imported documents, original paragraphs, reading position, and saved help or explanation attempts. |
| Speech | `AVSpeechSynthesizer` with its speech range callback to drive highlighting. Verify Spanish and English on a real iPhone. |
| PDF import | PDFKit for text extraction from simple digital PDFs. Complex layouts can produce unreliable reading order. |
| Notifications | `UserNotifications` for the optional local reading reminder. |
| AI help | Swift app → project REST backend → AI provider. Keep provider credentials on the backend. |

For paragraph help, the planned request contains the help mode, the selected
paragraph, and the reader's explanation when applicable. Let the reader know
what text will be sent and get consent before sending it. Check that quoted text
appears in the source and flag changed or missing numbers in rewrites. These
checks catch specific problems. AI feedback and rewrites can still change the
meaning. Reading and native speech should remain available during AI outages.

## Validation

- **Technical smoke test.** In Xcode, import a text file and a simple PDF,
  save and restore progress, verify speech highlighting on an iPhone, and round
  trip one REST request.
- **End-to-end test.** Use three representative text and PDF files to verify
  import, reading, listening, help, and resuming progress.
- **Usability test.** The proposal targets at least four of five participants
  importing a text, requesting help, and returning to the original without
  assistance. Observe which help options they use and whether feedback matches
  the original.

## Open decisions

- Confirm course approval, the delivery schedule, and whether the proposed
  native frameworks and backend satisfy the course rubric.
- Choose an AI provider and backend host after reviewing cost, quotas, and how
  submitted text is handled.
- Choose a repository license before publishing the source.
- Decide when to build the section mini quiz and choose its answer format and
  feedback behavior.
