import StillCore
import SwiftUI

struct TranscriptView: View {
    let meeting: Meeting
    let transcript: Transcript?
    let status: MeetingStatus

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
                    Text(status.detail)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(meeting.title)
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    let status: MeetingStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title)
            Text("\(meeting.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(status.label)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}


private extension MeetingStatus {
    var label: String {
        switch self {
        case .audioLost: "Audio lost"
        case .recording: "Recording"
        case .transcribed: "Transcribed"
        case .waiting: "Waiting for transcription"
        }
    }

    var detail: String {
        switch self {
        case .audioLost: "Still could not read the audio for this meeting."
        case .recording: "This meeting is still recording."
        case .waiting: "A Mac with Still transcribes this meeting when it is idle."
        case .transcribed: label
        }
    }
}
