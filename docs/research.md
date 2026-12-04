# Research and rationale

Margen began with a personal goal of reading more regularly and staying with
difficult texts. The November 2026 project handoff records the move from a
digital-habits and app-blocking concept to a reader the team could build and
test around that goal. The reader's core flow has no Family Controls
dependency. The [product context](product.md) describes the current design,
and the [Sunday milestone](sunday-milestone.md) defines the first demo.

## What shaped the design

The handoff explored a few ways to give readers help without breaking their
place in a text. These ideas inform the current design.

- The competition report looked at Storyteller, ElevenReader, Speechify,
  Readwise Reader, and open-source readers. Import and synchronized speech
  already have precedents. Margen's product hypothesis is that pairing those
  features with help for one paragraph, optional self-explanation, and easy
  access to the source will help readers recover from an interruption.
- Early sketches used semantic zoom to change the level of detail in a
  paragraph. The first version uses explicit controls for **Original** and
  **Claro**, so readers can see which version they are reading and switch
  back to check the source.
- Riddled inspired the idea of offering help alongside the reader's own work.
  **Explícalo tú** applies it to a passage by asking what the reader understood
  and grounding the feedback in that passage. [Riddled](https://www.riddled.ai/)
- The reading-friction report suggested asking readers about jargon, losing
  the thread, and leaving the app to look up explanations. The NotebookLM
  notes on Justin Sung inspired self-explanation and the proposed section
  quiz. Treat these summaries as prompts for interviews and feature ideas.
  The handoff lacks traceable sources for their quantitative claims.
- The technical report informed the choice to try native speech, plain text,
  and simple PDFs first. The [first-version plan](first-version.md) records
  the tests still needed to verify that combination on an iPhone.

## Evidence and what to test

The project proposal drew on four references. They motivate specific design
choices and leave the effects of Margen's reading flow open for testing.

- Bisra et al. studied prompted self-explanation across learning settings.
  The research motivates offering an attempt in the reader's own words.
  Evaluating AI feedback on a passage is a separate question.
  [Summary of the self-explanation meta-analysis](https://www.clearinghouse.edu.tum.de/wp-content/uploads/2023/09/CHU-KR-25_ENG_Bisra_2018_Selbsterklaerungen.pdf)
- Bastani et al. studied AI assistance and later performance in school
  mathematics. The study motivates paying attention to how help is offered.
  Its setting differs from reading.
  [High school mathematics study](https://pmc.ncbi.nlm.nih.gov/articles/PMC12232635/)
- Wood et al. reviewed text-to-speech and related read-aloud tools for people
  with reading difficulties. The review examines comprehension across those
  tools as a group, leaving the effect of synchronized highlighting open.
  [Read-aloud meta-analysis](https://pmc.ncbi.nlm.nih.gov/articles/PMC5494021/)
- Devaraj et al. documented factual errors in automatic text simplification,
  including changed or omitted information. This motivates preserving the
  original and flagging number differences in **Claro**.
  [Evaluating factuality in text simplification](https://aclanthology.org/2022.acl-long.506/)

The first usability test checks whether readers can import a file, ask for
help, and return to the original without assistance. Observe where readers
get stuck, whether they skip **Explícalo tú**, and whether the feedback matches
the source. A separate study could compare understanding after an optional
self-explanation prompt with understanding after **Claro** alone.
[Validation plan](first-version.md#validation)
