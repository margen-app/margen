# Sunday 50% milestone

The proposed delivery for **Sunday, December 6, 2026 (Lima time)** is a working
SwiftUI prototype that the team can build and run from Xcode. The demo can use
standard SwiftUI controls while Vidya works on design in parallel.

## What the demo should do

1. Import a `.txt` file from Files and display its paragraphs. Also try a simple,
   single-column PDF with selectable text through PDFKit.
2. Read a paragraph aloud using `AVSpeechSynthesizer`. Show its active paragraph
   and add word highlighting using the speech delegate's range callback.
3. Save the document and last paragraph with Core Data. Relaunch and resume.
4. Tap a paragraph, request **Claro** through one real REST call, and switch
   back to the untouched original. Send the selected paragraph after consent.
5. Confirm that local reading and speech still work when the network is off,
   and that failed AI requests show an error and let the reader retry.

If PDF extraction runs long, ship `.txt` first and report PDF as pending. If
word-range rendering runs long, show the active paragraph during native
playback. If the REST call stalls, keep the reading flow working and report
REST as incomplete. A local sample can illustrate the UI and must be labeled
as a mock. **Explícalo tú**, hints, number alerts, reminders, and the quiz can
follow this milestone. Check the rubric before deferring a required item.

## Team plan

These assignments are proposed for the two developers. Agree on stable document
and paragraph IDs, the progress interface, and the **Claro** response shape
before splitting the work. Use one shared Xcode project and keep branches small.

| When | Cristopher | Sebas |
| --- | --- | --- |
| Thursday | Create the Xcode project and the library/reader screens. Agree on the data model and interfaces. | Set up Core Data and the native speech prototype. Agree on interfaces and verify speech callbacks on a short passage. |
| Friday | Connect file import, the reader, and the Claro button. Own the backend REST request and response. | Save and restore reading progress. Connect playback, highlighting, and the active paragraph. |
| Saturday | Integrate both branches early. Test text/PDF import, Claro, and the return to the original. | Test pronunciation and highlighting on an iPhone if available. Check persistence after quitting and reopening. |
| Sunday | Rebuild from a fresh clone and submit the agreed deliverables. | Run the demo with Cristopher, including an offline or failed-request run. |

Vidya owns design. Use a basic library list, a scrollable reader, and a help
sheet to build independently of design handoff. Keep Saturday for integration
and Sunday for verification and delivery.

## Text-to-speech decision

Use **native iOS speech for the Sunday milestone**. `AVSpeechSynthesizer`
provides spoken text and the range the synthesizer is about to speak. Build each
utterance from the exact paragraph shown in the reader and convert the returned
`NSRange` against that same string. Test accents and punctuation in Spanish and
English. Native playback gives the demo a path without a cloud request or key.
[Apple speech delegate](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizerdelegate/speechsynthesizer(_:willspeakrangeofspeechstring:utterance:))

**Deepgram Aura is feasible for cloud playback.** The backend can call the
single-text REST endpoint and return MP3 audio for iOS to play. Aura offers
English and Spanish voices. The documented Aura REST response provides audio
without word timestamps. Playing a single paragraph is a reasonable follow-up
experiment. Continuous book playback would add chunking, buffering, and
handling for latency, usage limits, and failed requests. Accurate highlighting
would also need a separate alignment step. Measure these with representative
passages before choosing a provider. [Deepgram REST API](https://developers.deepgram.com/reference/text-to-speech/speak-request)
[Deepgram voices](https://developers.deepgram.com/docs/tts-models)
[Deepgram pricing](https://deepgram.com/pricing)

If cloud voices and synchronized highlighting both matter after Sunday,
**ElevenLabs** offers a documented endpoint that returns audio and character
timings. Test timing-to-source mapping in Spanish and English, including
numbers and punctuation. Both cloud options require a network request and
send the text to a provider. Keep native speech available as a fallback.
[ElevenLabs timing endpoint](https://elevenlabs.io/docs/api-reference/text-to-speech/convert-with-timestamps)

## Local credentials and delivery

Keep provider keys in server-side environment variables. Use ignored `.env`
files or `.dev.vars` for local backend configuration and commit only examples
with placeholders. The iOS app can carry the backend URL. An ignored
`.xcconfig` keeps local values out of Git, while any value embedded in the app
bundle can still be extracted. Share the Xcode project and scheme so the demo
builds on both developers' Macs.
