# Product context

Margen is a proposed iPhone reader that helps people get through difficult
reading and check what they understood. Readers bring their own texts, such as
class notes, study guides, research papers, articles, and books. The first
version targets plain text and simple digital PDFs.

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

1. **Import.** Open a supported file and find it again in your library.
2. **Read or listen.** Follow the text at your own pace or use text-to-speech.
   Deepgram marks the active paragraph and native speech highlights words.
   Reopen the document at your saved position.
3. **Ask for help.** Tap the paragraph that made you lose the thread. Try
   **Explícalo tú**, ask for a hint, or open **Claro**.
4. **Check and continue.** Return to the original paragraph and keep reading.
5. **Review a section.** A proposed mini quiz would let you answer questions
   after reading and revisit the source passages for anything you missed.

## Feature behavior

The planned experience centers on three views. The **Library** imports files
and reopens them at the saved position. The **Reader** shows the source and
playback controls. The **Paragraph help** view keeps the selected passage in
reach and offers three ways to get unstuck.

| Feature | What the reader can do | Scope |
| --- | --- | --- |
| Library and progress | Import `.txt` or a simple digital PDF and resume at the last saved position. | First version |
| Read aloud | Choose Deepgram for cloud audio with an active-paragraph indicator or listen offline with the iPhone voice and word highlighting. Playback speed is planned. | First version |
| **Explícalo tú** | Check your understanding in your own words. The AI describes what you covered and what you missed, quoting the passage. You can skip this step. | First version |
| **Pista** | Get a hint about which idea or relationship to look for, then take another pass at the paragraph. | First version |
| **Original / Claro** | Read a simpler version when dense language gets in the way and switch back to the source to check its wording. | First version |
| Number alerts | See a warning when a rewrite changes or drops a number. Compare the two versions to check the meaning. | First version |
| Reading reminder | Set an optional local reminder to return to a text. | Proposed for the course build |
| **Clave / Ejemplo** | Identify the main idea or see a concrete example of an abstract idea. | Later |
| Review marks | Revisit the paragraphs where you asked for help so you know where to focus a second reading. | Later |
| Mini quiz | Pick a completed section, try to recall what you read, and return to the source passages for anything you missed. | Proposed extension. Timing and answer format are open. |

## Reader control and source fidelity

Paragraph help starts when the reader selects a passage and requests it.
**Explícalo tú** is an invitation. Readers can open **Pista** or **Claro**
directly, ask for help after an attempt, or go straight back to reading.

Keep the imported text intact and label AI-generated content. For
**Explícalo tú**, feedback should quote the selected paragraph. A verbatim quote
lets readers inspect the source, and a number alert flags a specific
discrepancy. Readers can switch back to **Original** at any point to check
meaning and context. When AI is unavailable, the reader can keep reading and
listening.

## Product objectives

- Help readers recover from a difficult passage and continue their session.
- Give readers a way to check understanding through optional self-explanation
  and source-based feedback.
- Help readers identify what to revisit after they finish a section.

These are product goals. The first usability test checks whether people can
complete the reading flow. Evaluating effects on understanding or reading habits
would require further testing. [Research and rationale](research.md)
