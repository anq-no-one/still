# 1. Start over with a small recorder

Date: 2026-11-29

## Context

Version 1 grew to 45,000 lines: notes, a local language model, semantic search, translation, our own encryption, nearby sync and StoreKit. It recorded calls, but it did not name the speakers in Teams or Meet, and a Teams call grew it to 15 GB. The code of version 1 is under the tag `legacy-2026-11-29`.

## Decisions

**Speaker names come from the call app's live captions.** Teams and Meet put the speaker's name on each caption line. We record those lines as cues with times, and after the call each diarized voice takes the cue name that overlaps it most. A phrase that a caption covers takes the caption's name even when diarization joins two voices. Version 1 read active-speaker tiles and Meet's CSS class names, which change often.

**The Mac app is distributed with Developer ID, not the Mac App Store.** To read another app's captions, Still needs Accessibility, and the App Sandbox does not allow it. Granola ships the same way. The iPhone app stays in the App Store.

**Updates come from GitHub Releases through Sparkle.** The release publishes a notarized disk image and a signed `appcast.xml`. Sparkle checks the feed and installs the update, and the person can turn the checks off. We do not write our own updater.

**Two tracks instead of one mix.** The microphone is the owner, and a Core Audio process tap of the call app holds everyone else. So only the remote track needs diarization, and the owner's name comes from the caption that matches the microphone.

**Transcription runs in a child process.** `still-transcribe` handles one meeting and exits, so the models never stay in the menu-bar app's memory. It starts only when `IdlePolicy` allows it.

**iCloud Drive files, not CloudKit records.** A meeting is a plain folder in the app's iCloud container. iCloud syncs it, the MCP helper reads it directly, and there is no sync code to maintain. A lease file stops two Macs from transcribing the same meeting at the same time.

**Google Meet names have two sources.** The browser extension reads the caption DOM and sends it to `127.0.0.1:47311`. Only the extension's origin is accepted. Without the extension, Still reads Meet captions through Chrome's Accessibility tree.
