# Still

Still records your calls on the Mac, keeps the audio private in your iCloud, and writes down who said each phrase.

- **Records calls automatically.** It starts when Teams, Zoom, Slack, FaceTime, Meet in a browser and other call apps use the microphone, and stops when the call ends. Your microphone is one track (you), and the call app's own audio is the other track (everyone else).
- **Knows who is speaking.** During the call, Still reads the live captions of Microsoft Teams and Google Meet. They tell it the name of the person who speaks at each moment. After the call, on-device diarization separates the voices, and each voice takes the caption name it matches.
- **Transcribes when the Mac is free.** Transcription runs only on power or with a charged battery, with free memory, a cool Mac and no call in progress. It runs in a separate process that exits after each meeting.
- **Syncs through iCloud Drive.** Every meeting is a folder in the app's private iCloud container, so your Macs and iPhone see the same meetings. The iPhone app records in-person meetings, and a Mac transcribes them.
- **Serves transcripts over MCP.** `still-mcp` gives AI assistants three read-only tools: `list_meetings`, `get_transcript` and `search_transcripts`.

All audio and speech recognition stay on your devices.

## Meeting folder

```
Meetings/2026-11-29-180000-microsofteams-1a2b/
  meeting.json     title, app, start, end, tracks, Still version
  me.caf           your microphone, 16-bit PCM 16 kHz mono
  others.caf       the call app's audio
  cues.jsonl       caption names with times, written during the call
  transcript.json  phrases with speaker, start, end, text
  transcript.md    the same, to read
```

`Meetings/glossary.txt` corrects names and terms that speech recognition writes wrong. Open it from Settings ▸ Edit Glossary.

## Install on a Mac

Download [Still.dmg](https://github.com/anq-no-one/still/releases/latest/download/Still.dmg), open it and drag Still to Applications. Or in Terminal:

```sh
curl -fL -o /tmp/Still.dmg https://github.com/anq-no-one/still/releases/latest/download/Still.dmg \
  && hdiutil attach -nobrowse -quiet /tmp/Still.dmg \
  && ditto /Volumes/Still/Still.app /Applications/Still.app \
  && hdiutil detach -quiet /Volumes/Still && open /Applications/Still.app
```

Still is notarized by Apple and updates itself. To stop the update checks, turn them off in Settings ▸ Updates.

## Setup on the Mac

1. Open Still. It lives in the menu bar.
2. Allow the microphone and system audio recording when macOS asks.
3. In Settings, allow Accessibility. Still needs it to read Teams and Meet captions.
4. For Google Meet in Chrome, Arc, Edge or Brave, load the extension from Settings ▸ Show Google Meet Extension in Finder. Do it in each browser profile that you use for Meet, and keep Developer mode on: Chrome turns the extension off without it.
5. For Claude Code: `claude mcp add still -- /Applications/Still.app/Contents/Helpers/still-mcp`

## Build

Releases: [docs/release.md](docs/release.md).

```sh
bin/check.sh        # unit tests, MCP smoke test, Mac and iOS builds
xcodegen generate   # then open Still.xcodeproj
```

`git config core.hooksPath .githooks` runs `bin/check.sh` before each push. There is no hosted CI.

The core logic is a Swift package (`Sources/StillCore`, `StillMCP`, `StillCapture`, `StillEngine`), tested with `swift test`. `App/` holds the thin Mac and iOS apps.

## License

[MIT](LICENSE). Third-party models and code are listed in [NOTICE](NOTICE).
