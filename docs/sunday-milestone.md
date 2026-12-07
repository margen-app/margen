# Sunday 50% milestone

> Historical milestone note: the first version has since added reflowable EPUB,
> paragraph hints, **Explícalo tú**, number alerts, progressive import, bounded
> on-device PDF page recognition, and **Repaso**. The checks below remain the
> minimum 50% demo.

The proposed delivery for **Sunday, December 6, 2026 (Lima time)** is a working
prototype that the team can build and run from Xcode. The demo uses programmatic
UIKit: standard controls laid out in Swift code, so Vidya can work on design in
parallel.

## What the demo should do

1. Import a `.txt` file from Files and display its paragraphs. Also try a simple,
   single-column PDF with selectable text through PDFKit.
2. Read a paragraph aloud with Deepgram and show the active paragraph. Use
   native iOS speech to verify word highlighting and offline playback.
3. Save the document and last paragraph with Core Data. Relaunch and resume.
4. Tap a paragraph, request **Claro** through one real REST call, and switch
   back to the untouched original. Send the selected paragraph after consent.
5. Confirm that local reading and speech still work when the network is off,
   and that failed AI requests show an error and let the reader retry.

Demonstrate import and reopening with a simple digital PDF if available. Use
native speech for the offline run. If a provider fails during verification,
record the failure and the recovery path. Count a real response toward the
REST demo. **Explícalo tú**, hints, number alerts, and **Repaso** were delivered after
this milestone.

## Team plan

Use the shared Xcode project and the [development setup](development.md) to
split verification and improvements. These assignments are proposed for the
two developers.

| When | Cristopher | Sebas |
| --- | --- | --- |
| Before integration | Run the backend with live credentials. Check **Claro**, consent, and provider errors. | Verify Core Data restoration and both speech modes in Xcode. |
| Saturday | Test TXT/PDF import, **Claro**, and the return to the original. | Test pronunciation and highlighting on an iPhone if available. Check reminders and progress after reopening. |
| Sunday | Rebuild from a fresh clone and submit the agreed deliverables. | Run the demo with Cristopher, including an offline or failed-request run. |

Vidya owns design. Use a basic library list, a scrollable reader, and a help
sheet to build independently of design handoff. Keep Saturday for integration
and Sunday for verification and delivery.

## Text-to-speech decision

**Deepgram Aura** is the cloud voice. After the reader consents, the backend
requests MP3 audio for the selected paragraph. Aura REST returns audio, so the
reader indicates which paragraph is playing. Native iOS speech stays available
offline and uses the speech delegate's range for word highlighting. Test accents
and punctuation in Spanish and English on an iPhone.
[Deepgram REST API](https://developers.deepgram.com/reference/text-to-speech/speak-request)

## Local credentials and delivery

Keep provider keys in server-side environment variables. Use ignored `.env`
files or `.dev.vars` for local backend configuration and commit only examples
with placeholders. The iOS app can carry the backend URL. An ignored
`.xcconfig` keeps local values out of Git, while any value embedded in the app
bundle can still be extracted. Share the Xcode project and scheme so the demo
builds on both developers' Macs.
