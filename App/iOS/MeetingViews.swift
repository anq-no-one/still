import StillCore
import SwiftUI

struct TranscriptView: View {
    let meeting: Meeting
    let transcript: Transcript?

    var body: some View {
        List {
            Section {
                LabeledContent("App", value: meeting.app)
                LabeledContent("Started", value: meeting.startedAt.formatted(date: .abbreviated, time: .shortened))
                if let duration = meeting.duration {
                    LabeledContent("Length", value: Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                }
            }
            if let transcript {
                Section("Transcript") {
                    ForEach(Array(transcript.phrases.enumerated()), id: \.offset) { _, phrase in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(phrase.speaker) · \(Transcript.clock(phrase.start))")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text(phrase.text)
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Section {
                    Text("Not transcribed yet. A Mac with Still transcribes it when it is idle.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(meeting.title)
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    let transcribed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title)
            Text("\(meeting.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(transcribed ? "Transcribed" : "Waiting for transcription")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
