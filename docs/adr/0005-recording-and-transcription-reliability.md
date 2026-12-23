# 5. Recover recordings and publish one transcript

Date: 2026-12-01

## Decisions

**Run recovery when the Mac checks for transcription.** A relaunch can occur before a recording has been quiet for two minutes. Check again in the normal queue cycle. Skip recovery during a local recording. Read known CAF files when an interrupted start left the track list empty. At the three-hour limit, preserve the readable tracks of a partial recording. This extends ADR 4. Keep every audio file on disk.

**Wait for a declared track that has not arrived.** A Mac that shares the iCloud library can see a recording that another Mac is still writing. A file that grows does not finish its upload. When a declared track has no file in the meeting folder but other audio is there, do not close the recording, however old it is. A file that is present but does not open still follows the three-hour limit. A folder with no audio at all closes as lost after three hours. A recording stays open if one of its files never arrives.

**Check all declared tracks before starting speech recognition.** Request an iCloud download when a track does not open. Delay the retry so later meetings can run. Retry legacy empty transcripts once usable audio is available. The helper marks a new empty transcript as complete only after it verifies the inputs.

**Use a claim token and coordinate lease changes.** Selection can happen before a different worker writes a lease. Acquisition checks the current lease inside the coordinated write. Only the matching token can publish or release a claim. This protects workers that see the same lease file. Two offline Macs can still start work before iCloud shares their changes.

**Use transcript JSON as the completion record.** The Markdown export can fail on its own. Still can make Markdown from JSON again when someone opens a meeting or uses MCP. Keep reading the old Markdown file when no JSON exists.

**Stop the transcription helper when recording starts.** Release that process's claim after it exits. Keep the meeting in the queue so it can start again after the call. Continue to run each meeting in a separate process as in ADR 1.

**Apply caption evidence before the end of a phrase.** A stable caption can describe speech even when its text does not change. Use caption evidence to separate named speakers that one diarization turn joined. Require at least three words in the same order and close in time before the echo check removes a microphone phrase.

**Refresh the iPhone library when its metadata changes.** Request only meeting and transcript metadata for the list. Observe iCloud changes while the app is active. The iPhone and MCP use the same meeting status rules.
