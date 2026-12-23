# 8. Names in Google Meet

Date: 2026-12-23

## Status

Accepted. Tested in Chrome 159 against a mock page. Not yet confirmed in a live Meet call.

## Context

In December, 21 Chrome calls gave no caption. The caption DOM is described in the [notes of meet-transcriber](https://github.com/ddanilyuk/meet-transcriber/blob/HEAD/docs/meet-dom.md), recorded in live calls from September to November 2026. According to these notes:

- Some calls have the captions button inside a "Captions and translation" menu, and Still could not find it there.
- Meet does not update captions while its tab is hidden, because it draws them with `requestAnimationFrame`.
- Meet adds the speech of one person to one block, also after a long pause. Still closed a block for good after 6 seconds without a change.

Chrome also runs the old extension until someone reloads it, and Still did not say when the extension was silent.

## Decisions

- Open the menu once in each call, turn on captions and close the menu.
- Replace `requestAnimationFrame` with a timer in Meet while its tab is hidden. This changes the page itself, only on `meet.google.com`.
- Open a Meet caption again when its text grows. Teams makes a new row for each sentence, so its captions stay closed.
- When a Meet page opens, the extension compares its version with the manifest on disk. If they differ, it reloads itself and then the page. It does not reload the page during a call.
- Warn in the menu, and change the menu bar icon, when a browser call has no extension or no captions for one minute.
- When a call has only one other voice, speech that diarization missed belongs to that voice. In a group call it stays "Others", because a wrong name is worse than no name.

## Consequences

Chrome turns off an unpacked extension when it reloads and Developer mode is off. The setup text says to keep it on. An extension from before version 1.1 needs one manual reload.
