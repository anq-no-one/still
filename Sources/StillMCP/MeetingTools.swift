import Foundation
import StillCore

struct MeetingTools: Sendable {
    let library: Library

    static let definitions: [JSON] = [
        [
            "name": "list_meetings",
            "description": "List recorded meetings, newest first, with their ID, date, app, length, speakers and transcription status.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "limit": ["type": "integer", "description": "Most meetings to return. Default 20."],
                    "query": ["type": "string", "description": "Only meetings whose title, app or speaker names contain this text."],
                ],
            ],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "get_transcript",
            "description": "Return the full transcript of one meeting as Markdown. Each line has a timestamp and the speaker's name.",
            "inputSchema": [
                "type": "object",
                "properties": ["id": ["type": "string", "description": "Meeting ID from list_meetings."]],
                "required": ["id"],
            ],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "search_transcripts",
            "description": "Find transcript lines that contain the text, across all meetings. Returns meeting ID, time, speaker and line.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "query": ["type": "string"],
                    "speaker": ["type": "string", "description": "Only lines said by this speaker."],
                    "limit": ["type": "integer", "description": "Most lines to return. Default 30."],
                ],
                "required": ["query"],
            ],
            "annotations": ["readOnlyHint": true],
        ],
    ]

    func call(_ name: String, arguments: JSON) -> JSON {
        switch name {
        case "list_meetings":
            text(list(limit: arguments["limit"]?.int ?? 20, query: arguments["query"]?.string))
        case "get_transcript":
            transcript(arguments["id"]?.string ?? "")
        case "search_transcripts":
            search(arguments["query"]?.string ?? "", speaker: arguments["speaker"]?.string, limit: arguments["limit"]?.int ?? 30)
        default:
            failure("Unknown tool: \(name)")
        }
    }

    private func list(limit: Int, query: String?) -> String {
        let rows = library.meetings().lazy
            .map { meeting in (meeting, library.transcript(of: meeting.id)) }
            .filter { meeting, transcript in
                guard let query, !query.isEmpty else { return true }
                return ([meeting.title, meeting.app] + (transcript?.speakers ?? []))
                    .contains { $0.localizedCaseInsensitiveContains(query) }
            }
            .prefix(max(1, limit))
            .map { meeting, transcript in
                [
                    meeting.id,
                    meeting.startedAt.formatted(.iso8601),
                    meeting.title,
                    meeting.app,
                    meeting.duration.map { "\(Int($0 / 60)) min" } ?? "recording",
                    transcript.map { "speakers: \($0.speakers.joined(separator: ", "))" } ?? statusText(for: MeetingStatus(meeting: meeting, transcript: transcript)),
                ].joined(separator: " | ")
            }
        return rows.isEmpty ? "No meetings." : rows.joined(separator: "\n")
    }

    private func statusText(for status: MeetingStatus) -> String {
        switch status {
        case .audioLost: "audio lost"
        case .recording: "recording"
        case .waiting: "not transcribed yet"
        case .transcribed: "transcribed"
        }
    }

    private func transcript(_ id: String) -> JSON {
        guard Library.isValid(id), let meeting = try? library.meeting(id) else { return failure("No meeting with ID \(id).") }
        guard let markdown = library.markdown(of: meeting.id) else {
            if MeetingStatus(meeting: meeting, transcript: nil) == .audioLost {
                return text("The audio of \(meeting.title) can not be read, so Still can not transcribe it.")
            }
            return text("\(meeting.title) is not transcribed yet. Still transcribes it when the Mac is idle.")
        }
        return text(markdown)
    }

    private func search(_ query: String, speaker: String?, limit: Int) -> JSON {
        guard !query.isEmpty else { return failure("The query is empty.") }
        var lines: [String] = []
        for meeting in library.meetings() {
            guard let transcript = library.transcript(of: meeting.id) else { continue }
            for phrase in transcript.phrases where phrase.text.localizedCaseInsensitiveContains(query) {
                if let speaker, !phrase.speaker.localizedCaseInsensitiveContains(speaker) { continue }
                lines.append("\(meeting.id) [\(Transcript.clock(phrase.start))] \(phrase.speaker): \(phrase.text)")
                if lines.count >= max(1, limit) { return text(lines.joined(separator: "\n")) }
            }
        }
        return text(lines.isEmpty ? "No matches." : lines.joined(separator: "\n"))
    }

    private func text(_ value: String) -> JSON {
        ["content": [["type": "text", "text": .string(value)]]]
    }

    private func failure(_ message: String) -> JSON {
        ["content": [["type": "text", "text": .string(message)]], "isError": true]
    }
}
