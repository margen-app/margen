# Product context

Margen is an iPhone reader that helps people get through difficult
reading and check what they understood. Readers bring their own texts, such as
class notes, study guides, research papers, articles, and books. The first
version supports plain text, reflowable EPUB without DRM, and simple digital
PDFs. Pages without selectable text can be recognized on the device in small,
optional batches.

## Problem and audience

A dense paragraph can interrupt an entire reading session. Readers may lose the
thread, leave the app to find an explanation, or stop reading. A simpler version
can help in the moment. Explaining the idea in their own words gives readers a
way to check whether they understood it.

The initial audience is students reading dense material and people trying to
get back into reading. The project started from a personal goal of reading more
regularly, staying focused, and understanding difficult passages. The product
focus is the moment a reader gets stuck. They can ask for help in place, check
the answer against the source, and keep going from the same paragraph.

## How a reading session works

The reader decides when to switch between reading, listening, and asking for
help.

1. **Open Margen.** A short launch animation leads into **Inicio**. Resume
   your latest document or open **Biblioteca** to choose or import a file. The
   app has three bottom tabs—**Inicio**, **Biblioteca**, and **Repaso**—and each
   keeps its own navigation context.
2. **Read or listen.** Open a document in **Lector** and follow the text at
   your own pace or use text-to-speech. A long imported paragraph appears as
   bounded reading blocks, so a dense wall of text does not fill the screen.
   Reading flows in two modes: the default **scroll** mode moves like a book
   without page breaks, and the **paged** mode advances one full page per
   horizontal swipe, Apple Books style, with a page and section cue. Tapping a
   block reveals its actions; Deepgram marks the active block and native
   speech highlights words. Reopen the document at your saved paragraph.
3. **Ask for help.** Use **Entender** beside the reading block that made you
   lose the thread. A compact sheet opens on that exact fragment with **Pista**,
   **Claro**, and optional **Explícalo tú** near the top, and expands when you
   need room. **Escuchar** reads the same block offline or through Deepgram.
4. **Check and continue.** Return to the original paragraph and keep reading.
5. **Review a section.** **Repaso** lets readers answer three questions about a
   bounded section they already read and revisit the exact source passage for
   anything they missed. Saved attempts and their citations stay inside the
   **Repaso** tab so going back restores the same quiz.

## Feature behavior

The core design has three root tabs. **Inicio** gives readers a shortcut to
their latest document. **Biblioteca** lists imported files and handles import.
**Repaso** chooses a real document and opens saved attempts. **Lector** displays
the open document and playback controls and hides the tab bar while someone is
reading. **Ayuda del fragmento** is a compact sheet that keeps the selected
reading block in reach and expands when a choice or the explanation editor needs
room. The launch animation is a transition into **Inicio**.

| Feature | What the reader can do | Scope |
| --- | --- | --- |
| Launch and home | See a brief launch animation, then continue the latest document from **Inicio** or open **Biblioteca**. | First-version design |
| Library and progress | Import `.txt`, reflowable EPUB without DRM, or a simple digital PDF and resume at the last saved position. EPUB is read by chapter and PDF by page. | First version |
| Reading blocks | Long paragraphs are displayed as bounded blocks that favor sentence and whitespace breaks. The reader scrolls freely in the default mode or swipes one full page at a time in the paged mode; both load the next bounded window at the edges. Tapping a block reveals **Escuchar** and **Entender**; they stay hidden otherwise. The imported paragraph, saved position, and citations keep their original identity. | First version |
| Reading modes | Choose between **scroll** (vertical, continuous) and **pages** (horizontal, full-page swipes with a page and section cue) from the reader toolbar. The choice is remembered and the saved position works in both. | First version |
| Images in EPUB | Figures embedded in a reflowable EPUB are exported during import and shown in reading order, with a full-screen preview. PDF pages keep the existing page-image view and scanned-page recognition. | First version |
| Scanned PDF pages | On demand, recognize text from a small group of already imported pages without selectable text, preview it, and keep it or discard it. No camera. | Best effort, first version |
| Read aloud | Choose Deepgram for cloud audio with an active-block indicator or listen offline with the iPhone voice and word highlighting. The player bar mirrors Apple Books: speed, elapsed and remaining time, ±15-second skips and a central play/pause. Pause, resume, and stop are available. | First version |
| Reading streak | Opening the app once a day builds a streak, celebrated at milestones (3, 7, 14, 30, 50, 100, 365 days). **Inicio** shows the streak with a small 13-week calendar of active days, Anki style. Everything stays on the device. | First version |
| **Explícalo tú** | Check your understanding in your own words. The AI describes what you covered and what you missed, quoting the selected reading block. You can skip this step. | First version |
| **Pista** | Get a hint about which idea or relationship to look for, then take another pass at the paragraph. | First version |
| **Original / Claro** | Read a simpler version when dense language gets in the way and switch back to the source to check its wording. | First version |
| Number alerts | See a warning when a rewrite changes or drops a number. Compare the two versions to check the meaning. | First version |
| Reading reminder | Set an optional local reminder to return to a text. | First version |
| **Clave / Ejemplo** | Identify the main idea or see a concrete example of an abstract idea. | Later |
| Review marks | Revisit the paragraphs where you asked for help so you know where to focus a second reading. | Later |
| **Repaso** | In the **Repaso** tab, pick a real document, choose a bounded section you already read, answer three multiple-choice questions, and open the exact source paragraph for anything you missed. Attempts are saved locally and readable offline. The **Repaso** sheet opened from the reader uses the same citation route and Back returns to the same result. | First version |

## Reader control and source fidelity

The reader stays quiet: text reads like a book page, and the per-block
**Escuchar** and **Entender** actions appear only when the reader taps a block.
Both actions use exactly that block, and only the block being played is
highlighted, with a text label, so state never relies on color alone. In the
scroll mode the reader moves freely and loads more at the edges; in the paged
mode one swipe flips a full page and the indicator names the section and page.
Long paragraphs may be split for display, but the imported string, logical
paragraph, saved position, and review citations keep the original paragraph
identity. **Explícalo tú** is an invitation. Readers can open **Pista** or
**Claro** directly, ask for help after an attempt, or go straight back to
reading.

Keep the imported text intact and label AI-generated content. For
**Explícalo tú**, feedback should quote the selected block. Verbatim quotes are
checked against the block; citations that do not match are discarded. A number
alert flags added or missing figures in **Claro**. Readers can switch back to
**Original** at any point to check meaning and context. When AI is unavailable,
the reader can keep reading and listening. AI requests are per-action: only the
selected reading block, or the reader-selected section for **Repaso**, leaves
the device after explicit consent. The iPhone keeps the source file, paragraphs,
reading position, and saved reviews locally.

## Product objectives

- Help readers recover from a difficult passage and continue their session.
- Give readers a way to check understanding through optional self-explanation
  and source-based feedback.
- Help readers identify what to revisit after they finish a section.

These are product goals. The first usability test checks whether people can
complete the reading flow. Evaluating effects on understanding or reading habits
would require further testing. [Research and rationale](research.md)

On first launch, Biblioteca also receives three bundled examples through the
same import pipeline as Biblioteca → +: *Cuentos de amor de locura y de
muerte* by Horacio Quiroga and *Don Quijote* by Miguel de Cervantes (both
public-domain editions from Project Gutenberg), and *El ciclo del agua* from
NASA Space Place (NASA, public domain). They import one at a time while
reading stays available, they appear once per device, and deleting an example
keeps it deleted.
