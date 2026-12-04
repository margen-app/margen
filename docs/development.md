# Development setup

The starter has one iPhone app target in SwiftUI and a local REST server. Use
Xcode 16 or later on macOS and an iOS 17 or later simulator. The REST server
uses Node.js 22 or later and the built-in HTTP and fetch APIs.

## Run locally

Start with the local reading flow, then configure the providers you want to
test.

1. Open the project from the repository root with
   `open Margen.xcodeproj`. Select the shared **Margen** scheme and run it on
   an iPhone simulator.
2. Put a UTF-8 TXT file with a blank line between paragraphs in Files. You can
   drag the file onto the simulator to make it available there. Import it from
   **Biblioteca**. Try a digital, single-column PDF to check PDFKit import.
3. Copy `backend/.env.example` to `backend/.env`. Set
   `DEEPSEEK_API_KEY` for **Claro** and `DEEPGRAM_API_KEY` for cloud speech.
   You can configure the two providers independently.
4. From the repository root, run
   `node --env-file=backend/.env backend/server.mjs`.
   Check the local server with `curl http://localhost:8787/health`.

The server defaults to DeepSeek's OpenAI-compatible API and the
`deepseek-v4-flash` model. To use another OpenAI-compatible endpoint that
serves a DeepSeek model, set `DEEPSEEK_BASE_URL` to the API base URL, which
may include a version path such as `/v1`. Set `DEEPSEEK_MODEL` to the
model name expected by that endpoint. The server appends
`/chat/completions`. Deepgram voices for Spanish and English are
configurable in the same environment file.
[DeepSeek API](https://api-docs.deepseek.com/)
[Deepgram voices](https://developers.deepgram.com/docs/tts-models)

On a physical iPhone, select your signing team in **Signing & Capabilities**.
If needed, give the target a unique bundle identifier. For REST on an iPhone,
point the `MARGEN_API_BASE_URL` build setting at a reachable HTTPS instance
of the backend. The starter server listens on loopback for local development.
An externally reachable server needs access and usage controls before the
team exposes paid provider routes.

## Code map

The two screens are **Biblioteca** and the reader. The help sheet completes
the three-view flow. Each view, service, and data model lives in its own folder.

| Location | Responsibility |
| --- | --- |
| [Views](../Margen/Views) | Files picker, reader and playback controls, and **Original / Claro** help sheet. |
| [Persistence](../Margen/Data/Persistence.swift) | Core Data entities, stable document and paragraph IDs, and the last-read paragraph. |
| [Document importer](../Margen/Data/DocumentImporter.swift) | TXT decoding, PDFKit extraction, and splitting text at blank lines while retaining the full extracted text. |
| [Reader API](../Margen/Services/ReaderAPI.swift) | App-side REST client configured by the Xcode build setting. |
| [Speech](../Margen/Services/ParagraphSpeech.swift) | Deepgram MP3 playback and native speech with word highlighting. |
| [Reminders](../Margen/Services/ReadingReminder.swift) | Optional local notification to return to the document in 24 hours. |
| [REST server](../backend/server.mjs) | Validation, provider authentication, and forwarding the selected passage. |

The server returns JSON from `POST /v1/claro` and MP3 audio from
`POST /v1/speech`. The **Claro** request sends only the chosen paragraph.
The speech request adds the detected voice language. Both actions ask before
sending the passage. Keep provider credentials in the server's environment.

## Smoke checks

Use your own, public-domain, or appropriately licensed text. These checks
cover the minimum course-demo path after setup.

1. Import a TXT file and a simple PDF. Scroll to a later paragraph, quit
   Margen, and reopen the document. Check that the reader resumes there.
2. Use **Escuchar en el iPhone** with the backend stopped. Check that a Spanish
   passage plays and highlights words. Try an English passage on an iPhone.
3. Use **Escuchar con Deepgram**. Confirm the prompt, wait for audio, and
   check that the selected paragraph indicates playback. Try stopping while
   audio is loading.
4. Open **Entender este párrafo** and tap **Enviar y ver Claro**. Verify that
   DeepSeek returns a labeled rewrite. Switch to **Original** and compare
   it with the imported text. Stop the server and check the failure and retry.
5. In the reader's bell menu, schedule a local reminder and remove it. On a
   device, verify the notification permission flow and delivery.

For the report, research the native tools that the app uses and include
official references. Core Data and REST are required separately.
[Course context](first-version.md#course-context)
[Apple PDFKit](https://developer.apple.com/documentation/pdfkit)
[Apple AVFoundation](https://developer.apple.com/documentation/avfoundation)
[Apple UserNotifications](https://developer.apple.com/documentation/usernotifications)
