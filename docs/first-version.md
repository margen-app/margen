# First-version plan

The first build should demonstrate a complete reading session with the reader's
own text. The proposed screens are a **Library**, a **Reader**, and a
paragraph-help view with **Explícalo tú**, **Pista**, and **Claro**.
See the [Sunday milestone](sunday-milestone.md) for the smaller 50% delivery.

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

Start with reading and saved progress. Add each kind of help after the reader
can reliably return to the original.

1. Import a `.txt` file, split it into paragraphs, and save reading position.
2. Add simple digital PDF import and read-aloud with highlighting and speed.
3. Connect **Claro** to the REST endpoint and let readers switch back to the
   original paragraph.
4. Add **Explícalo tú**, hints, and number alerts. Include the optional local
   reading reminder if confirmed for the course build.
5. Test the flow with representative files and a small group of readers.

The first version focuses on plain text and simple PDFs with selectable text.
EPUB, scanned PDF OCR, a book catalog, whole-document summaries, gesture-based
text transformations, advanced voice controls, background audio, and timers are
outside this build. The section mini quiz is a proposed extension from the
later product discussion. See the [product context](product.md) for the purpose
and scope of each feature.

## Proposed implementation

The iPhone app handles import, persistence, and speech locally. Paragraph help
uses a REST service.

| Area | Direction |
| --- | --- |
| App | Swift and SwiftUI for iPhone. The core flow has no Family Controls dependency. |
| Local data | Core Data for imported documents, original paragraphs, reading position, and saved help or explanation attempts. |
| Speech | Deepgram Aura through REST, with `AVAudioPlayer` and an active paragraph indicator. Offline speech uses `AVSpeechSynthesizer` and its word-range callback. |
| PDF import | PDFKit for text extraction from simple digital PDFs. Complex layouts can produce unreliable reading order. |
| Notifications | `UserNotifications` for the optional local reading reminder. |
| AI help | Swift app → project REST backend → DeepSeek through an OpenAI-compatible chat-completions endpoint. Keep provider credentials on the backend. |

The proposed data model keeps source paragraphs distinct from generated help
and any saved explanation attempts. Agree on stable document and paragraph IDs
before integrating import, playback, progress, and paragraph help. The Sunday
prototype needs a document, its ordered paragraphs, and the last-read paragraph.

For paragraph help, the planned request contains the help mode, the selected
paragraph, and the explanation the reader chooses to submit when applicable.
Explain that the text goes to an external service and get consent before
sending it. Treat the selected text as document content throughout the request.
Check that quoted text appears in the source and flag changed or missing
numbers in rewrites. AI feedback and rewrites can still change the meaning.
Keep reading and native speech available during AI outages, with a retry path
for failed help requests.

## Validation

Use your own, public-domain, or appropriately licensed texts for the demo.
The end-to-end and usability checks are the proposed week 7 targets.

- **Technical smoke test.** In Xcode, import a text file and a simple PDF,
  save and restore progress after relaunch, verify speech highlighting in
  Spanish and English on an iPhone, and complete one real REST request. Repeat
  reading and native playback offline.
- **End-to-end test.** Complete import, reading, listening, help, and resuming
  progress without a crash on three files spanning `.txt` and single-column
  digital PDFs.
- **Usability test.** The proposal targets at least four of five participants
  importing a text, requesting help, and returning to the original without
  assistance. Observe which help options they use and whether feedback matches
  the original.

## Open decisions

Track these decisions here as the team confirms them. The Sunday document
records proposed roles and the demo plan.

- Confirm course approval, the delivery schedule, and whether the proposed
  native tools and backend satisfy the course rubric. Confirm whether the
  local reminder belongs in the course build.
- Choose a backend host for a device demo after reviewing access, cost, quotas,
  and how submitted text is handled.
- Confirm the final project name and choose a repository license.
- Decide when to build the section mini quiz and choose its answer format and
  feedback behavior.
