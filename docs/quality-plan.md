# Quality plan

Date: 2026-12-04

Still must give a person a record of a call that they can trust: all of the audio, who said each phrase, and what the phrase said. This plan sets the quality targets and the work to reach them.

## Baseline

On 2026-12-04 we read the 16 meetings in the library from 30 November to 3 December. We do not use them as a baseline, because they do not tell which version of Still recorded them. Most of them came from versions before 2.0.4. The problems that we saw:

- 7 of 16 meetings have `lostAudio`. 6 of them are false starts shorter than 30 seconds. One is a Teams call of 32 minutes with no audio.
- A Safari call of 18 minutes has only the microphone track and no transcript.
- Two transcripts stop before the end of the call: Teams 41 of 57 minutes, Zoom 3 of 8 minutes.
- Teams captions gave real names. Meet calls gave no names for other people, only "Speaker 1", "Speaker 2" and "Others".
- Russian and Ukrainian speech of other people often became English text with no meaning. The owner's speech on the microphone was mostly correct.

**Root cause found on 2026-12-04.** In every 2.0.4 call recorded with AirPods Max, `others.caf` is exactly half as long as the call. When a call starts, the Bluetooth headset changes from 48 kHz to 24 kHz. The process tap kept the 48 kHz format from the start, so the call audio was written at double speed. Speech recognition then made English text with no meaning, and the other speakers stopped at the middle of the call. A copy of one meeting played at half speed gave a correct transcript. The same change of device stops `AVAudioEngine`, which explains a microphone track of 6 seconds in an 8 minute Zoom call. The next release reads the device sample rate when it changes, restarts a track that receives no audio for 3 seconds, fills the gap with silence so that the tracks stay aligned, and tells the person when call audio does not arrive.

From the first release after 2.0.4, each new `meeting.json` has `recordedWith`, for example `Still 2.0.5 (202612041200)`. Compare quality only between meetings with a known version.

## Quality targets

A release must meet these targets on the reference set (see Measurement).

| Area | Target |
|---|---|
| Capture | No `lostAudio` on a call that lasts more than 1 minute. Both tracks exist for every call app that we support, Safari included. |
| False starts | No meeting folder for microphone use shorter than 30 seconds without call audio. |
| Coverage | The transcript covers the call to within 1 minute of its end. |
| Speaker names | In Teams and in Meet with captions on, at least 90% of the words of other people have a real name, not "Speaker N" or "Others". |
| Speaker accuracy | At least 95% of words go to the correct person. |
| Language | Each phrase is in the language that the person spoke. Text in a language that nobody spoke is a failure. |
| Word accuracy | Word error rate is at most 15% in English and at most 20% in Russian and Ukrainian, on clear audio. |
| Time to transcript | On power, the transcript is ready less than 15 minutes after the call ends. |
| Traceability | Each meeting tells which version recorded it (`recordedWith`) and which version and models transcribed it (`transcribedWith`). |

## Work, in order

1. **Stop the loss of audio.** Done for device changes (see Baseline). Still to check in a live call: a Safari call, and a call where the headset connects or disconnects during the call.
2. **Stop false starts.** ADR 5 keeps every audio file, so hide such meetings in the list and do not delete them: a meeting shorter than 30 seconds with no call audio.
3. **Transcribe the full call.** The double-speed call track probably explains the Zoom call that stopped at 3 of 8 minutes, because its call track was 4 minutes long. Check after the next calls. Find why the transcripts of the Teams and Zoom calls stop early. Make the helper fail loudly when the transcript ends long before the audio.
4. **Use the correct language.** The double-speed call track probably caused most of the English text with no meaning. Check again after the next calls before more work. Find the language of each part of the audio before recognition, or let the person set the languages of a meeting. Mixed Russian, Ukrainian and English calls are the normal case.
5. **Names in Meet.** The extension was connected in the Meet calls of 2 and 3 December, because it gave the meeting titles. But it sent no caption rows. It finds captions and the captions button only by English labels (`aria-label="Captions"`, "Turn on captions"). Check in a live Meet call whether the captions were on and whether Meet uses other labels. Then find the captions by a structure that does not depend on the language, and tell the person when captions are off.
6. **Record the transcription version.** Done: `transcript.json` has `transcribedWith`, for example `Still 2.0.5 (1) · Parakeet TDT 0.6B v3 · pyannote community-1`.
7. **Decisions and action items.** Only after items 1 to 5 meet their targets. Until then, an AI assistant reads the transcript through MCP.

## Measurement

- Keep a reference set of recordings with consent: one Teams, one Meet and one Zoom call, each in English and in mixed Russian, Ukrainian and English. Write a correct transcript with speakers for each one by hand. Keep the set out of the repository.
- Add a script that transcribes the reference set and calculates word error rate, speaker accuracy, named-speaker share and coverage. Run it before each release and write the results to the release notes.
- For real use, read the library each week: count `lostAudio`, meetings without transcripts, and short transcripts, by `recordedWith`.
