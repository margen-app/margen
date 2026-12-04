# Margen

Margen is a proposed iPhone reader for students working through dense material
and people getting back into reading. When a difficult paragraph breaks your
flow, Margen helps you understand it and keep reading.

The planned experience has three parts. Import your own text and resume it from
your library. Read or listen with synchronized highlighting. When you get stuck,
select a paragraph and ask for a hint, open **Claro** for a simpler version, or
try **Explícalo tú** to get feedback on your own explanation. You can always
return to the original. Reading and listening are designed to work offline.

## Run the starter

Run `open Margen.xcodeproj` from the repository root on a Mac with Xcode 16
or later. Select the shared **Margen** scheme and run on an iPhone simulator
with iOS 17 or later. In **Biblioteca**, import a TXT or a PDF with selectable
text from Files. Local import, saved progress, and iPhone speech work
independently of the backend.

To try **Claro** and Deepgram, run the local REST backend on the same Mac with
Node.js 22 or later. Copy the environment example, fill in the provider keys
in the ignored `backend/.env` file, and start the server.

```sh
cp backend/.env.example backend/.env
# Fill in DEEPSEEK_API_KEY and DEEPGRAM_API_KEY in backend/.env.
node --env-file=backend/.env backend/server.mjs
```

The simulator uses `http://localhost:8787`. See the setup guide for device
signing, provider configuration, and smoke checks.
[Development setup](docs/development.md)

## Where the project stands

The SwiftUI base includes **Biblioteca**, a reader, and a paragraph-help sheet
with **Original / Claro**. **Pista**, **Explícalo tú**, and numeric checks are
later work. Margen is proposed for Cibertec's Desarrollo de Aplicaciones Móviles
II course. The intended release is open source, and the license is still open.

The proposed 50% demo is **Sunday, December 6, 2026, Lima time**. The demo
starts with a `.txt` import, native speech, saved progress, and one real
**Claro** request with a return to the original. The team will also try a
simple digital PDF, Deepgram playback, and native word highlighting.
[Sunday milestone and team assignments](docs/sunday-milestone.md)

## Start contributing

Read the product context before picking up a task. Use the milestone to choose
work for the Sunday demo and the first-version plan to check the broader scope.

- See how the library, reader, and paragraph help fit together, including how
  readers return to the original and when they can skip self-explanation.
  [Product context](docs/product.md)
- Find the SwiftUI, Core Data, and REST direction, the course requirements, and
  the checks the team plans to run in Xcode and on an iPhone.
  [First-version plan](docs/first-version.md)
- Trace the idea from the original project discussion to the research that
  informed the reader and the hypotheses the team still needs to test.
  [Research and rationale](docs/research.md)
- Follow the repository guidance when implementing features or updating project
  decisions. [Agent guidance](AGENTS.md)
