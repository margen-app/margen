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

## Reading experience references, checked December 2026

The reader's tools follow Apple Books behavior, taken from official Apple
sources rather than rebuilt from screenshots. Apple's guides describe turning
pages from the page margins, **Themes & Settings** for text size, fonts,
spacing, margins, and page-turn style, bookmarks and a **Contents** area that
lists them, and highlights and notes whose list routes back to the passage.
[Read books in Books on iPhone](https://support.apple.com/guide/iphone/read-books-iphc1af7c57/ios)
also documents Line Guide, which dims the page except one emphasized line that
moves by dragging or tapping; Margen's Line Guide copies that behavior and adds
VoiceOver adjustment.
[Annotate books in Books on iPhone](https://support.apple.com/guide/iphone/annotate-books-iph17bf340c1/ios)
documents highlight, note, translate, search, and copy on a text selection;
Margen keeps translation in the system selection menu instead of adding a
translation service.

For page turns, UIKit offers
[`UIPageViewController.TransitionStyle.pageCurl`](https://developer.apple.com/documentation/uikit/uipageviewcontroller/transitionstyle-swift.enum/pagecurl).
Margen's pager remains a paging scroll view, so it uses the
[`UIView.transitionCurlUp`](https://developer.apple.com/la/documentation/uikit/uiview/animationoptions/transitioncurlup)
view transition for **Curl** while retaining its existing page composition.
The settings also offer slide, fade, and no animation, with Reduce Motion
forcing the nonanimated flip.

Deepgram's official text-to-speech documentation informed the audio work.
[The TTS input limit](https://developers.deepgram.com/docs/text-to-speech) is
2,000 characters per request for Aura models, and
[the chunking guide](https://developers.deepgram.com/docs/tts-text-chunking)
recommends sentence-boundary chunks for naturalness and warns against splitting
a single sentence across requests. Margen chunks sentence-aware under its
1,800-character per-request budget. The
[encoding and response documentation](https://developers.deepgram.com/docs/tts-encoding)
shows that the REST `/v1/speak` response is the audio file plus headers, with no
word timestamps, so cloud playback shows a truthful block-level indicator
instead of simulated word sync. As a possible future path,
[Deepgram speech-to-text](https://developers.deepgram.com/docs/utterances)
returns word-level start and end times; sending generated speech through STT to
recover alignment would be extra processing of the reader's audio and would
need its own explicit disclosure and consent, so Margen documents it here
rather than doing it silently.
