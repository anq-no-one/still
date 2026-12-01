# 4. The transcription queue is visible, and lost audio closes the recording

Date: 2026-12-01

## Decisions

**The menu shows the transcription queue and a Transcribe Now button.** The idle check uses the load average. On a Mac that builds code or syncs iCloud Drive, the load average stays high for hours, so meetings waited with no visible reason. The menu now shows the meeting in progress, the queued meetings, the failed meetings and the reason for the wait. Transcribe Now ignores the idle check and retries failed meetings. It does not start during a call, because transcription must not take CPU from the recording.

**The queue keeps the oldest meeting first.** This is the same order as before. Transcribe Now is the way to get a new meeting quickly.

**A recording whose audio can not be read closes after the lease time (three hours) as "audio lost".** Recordings from before [ADR 2](0002-recording-survives-a-crash.md) are AAC files with no packet table, and their audio can not be read. They stayed open as "recording" for ever. Three hours without a change is longer than any live recording waits between writes, so a recording that another Mac still writes stays open. A lost recording does not go into the queue, and the MCP server shows "audio lost". Still does not delete the files.

**Words between diarized turns stay with the speaker around them.** Diarization skips short words. Such words went into separate "Others" phrases and cut sentences in two.
