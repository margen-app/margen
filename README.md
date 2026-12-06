# Margen

Margen is an iPhone reader for students working through dense material and people
getting back into reading. When a difficult paragraph breaks your flow, Margen
helps you understand it and keep reading.

The app imports your own TXT, reflowable EPUB without DRM, or simple digital PDF.
Read or listen with a saved position and synchronized highlighting. When you get
stuck, select a paragraph and ask for a hint, open **Claro** for a simpler
version, or try **Explícalo tú** to get feedback on your own explanation. You can
always return to the original. **Repaso** adds three questions about a section
you already read and routes back to the exact source paragraph. Reading, native
speech, and saved reviews work offline.

## Run the app

Run `open Margen.xcodeproj` from the repository root on a Mac with Xcode 16 or
later. Select the shared **Margen** scheme and run on an iPhone simulator with
iOS 17 or later. Xcode resolves the pinned Readium 3.11.1 package. In
**Biblioteca**, import a TXT, EPUB, or PDF from Files. Local import, saved
progress, native speech, Vision page recognition, and saved repaso attempts work
independently of the backend.

To try **Claro**, **Pista**, **Explícalo tú**, **Repaso**, and Deepgram, run the
local REST backend on the same Mac with Node.js 22 or later. Copy the environment
example, set server-side provider values in the ignored `backend/.env`, and start
the server.

```sh
cp backend/.env.example backend/.env
# Set the AI provider URL, model, and key, and add the Deepgram key.
node --env-file=backend/.env backend/server.mjs
```

`DEEPSEEK_BASE_URL` is any HTTPS OpenAI-compatible base URL, including a version
path such as `/v1`; `DEEPSEEK_MODEL` is the exact model identifier. The app never
receives the key. The simulator uses `http://localhost:8787`. See the setup guide
for device signing, provider configuration, tests, and smoke checks.
[Development setup](docs/development.md)

## Checks

```sh
node --test backend/test/*.test.mjs
xcodebuild test -project Margen.xcodeproj -scheme Margen \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

The [Margen CI workflow](.github/workflows/ios.yml) runs both. The Linux work
environment cannot compile the iOS target; use CI or a Mac for that check.

## Where the project stands

This branch implements the first version: three bottom tabs (**Inicio**,
**Biblioteca**, **Repaso**), a reader with bounded display blocks and
**Anterior**/**Siguiente** fragment controls for long paragraphs, a compact
paragraph help sheet, playback controls, reminders, and saved repaso
attempts. EPUB is opened through Readium by reading-order resource; PDF text is
extracted by page; Vision can recognize a small group of already imported pages
that lack selectable text. Camera capture, accounts, cloud sync, background
audio, a PDF editor, and visual polish are outside this build. The web prototype
remains a reference.

Margen is proposed for Cibertec's Desarrollo de Aplicaciones Móviles II course.
The intended release is open source, and the license is still open. The earlier
50% demo is described in the Sunday milestone.
[Sunday milestone and team assignments](docs/sunday-milestone.md)

## Start contributing

Read the product context before picking up a task.

- See how the library, reader, **Repaso**, and paragraph help fit together,
  including how readers return to the original and when they can skip
  self-explanation. [Product context](docs/product.md)
- Find the SwiftUI, Core Data, Readium, Vision, and REST direction, the course
  requirements, and the checks the team plans to run.
  [First-version plan](docs/first-version.md)
- Trace the idea from the original project discussion to the research that
  informed the reader and the hypotheses the team still needs to test.
  [Research and rationale](docs/research.md)
- Follow the repository guidance when implementing features or updating project
  decisions. [Agent guidance](AGENTS.md)
