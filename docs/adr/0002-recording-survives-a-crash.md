# 2. A recording survives a crash

Date: 2026-11-30

## Decisions

**Tracks are uncompressed 16-bit PCM, not AAC.** An AAC file can not be read until it is closed, so a crash or a forced quit lost the whole call. PCM can be read at any time. The cost is about 115 MB for each hour of each track instead of about 14 MB.

**At launch, Still closes recordings that an earlier run left open.** A recording without an end time is closed when its audio can be read and none of its files changed for two minutes. Its end time is the last write. A recording that another Mac still writes keeps changing, so it stays open.

**The microphone tap closure is `@Sendable`.** AVFoundation calls it on its own queue. Without `@Sendable`, Swift 6 makes the closure part of the main actor, and the first audio buffer stops the app.

**The system-audio permission is read through the private `TCCAccessPreflight`.** macOS has no public call that reads it. To show the prompt, Still creates a tap and destroys it at once.
