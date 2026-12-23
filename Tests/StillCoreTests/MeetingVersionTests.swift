import Foundation
import Testing
@testable import StillCore

@Suite struct MeetingVersionTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func describesTheAppVersionAndBuild() {
        let info: [String: Any] = ["CFBundleShortVersionString": "2.0.5", "CFBundleVersion": "202612041200"]

        #expect(AppVersion.describe(info) == "Still 2.0.5 (202612041200)")
    }

    @Test func meetingFileKeepsTheVersionThatRecordedIt() throws {
        let meeting = Meeting(id: "v", title: "Sync", app: "Zoom", startedAt: start, recordedOn: "mac", recordedWith: "Still 2.0.5 (1)")

        let decoded = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))

        #expect(decoded.recordedWith == "Still 2.0.5 (1)")
    }

    @Test func meetingFileFromAnOlderVersionStillOpens() throws {
        let json = #"{"id":"old","title":"Sync","app":"Zoom","startedAt":0,"recordedOn":"mac","tracks":[]}"#

        let decoded = try JSONDecoder().decode(Meeting.self, from: Data(json.utf8))

        #expect(decoded.recordedWith == nil)
    }

    @Test func transcriptFileFromAnOlderVersionStillOpens() throws {
        let json = #"{"phrases":[],"verifiedInputs":true}"#

        let decoded = try JSONDecoder().decode(Transcript.self, from: Data(json.utf8))

        #expect(decoded.speechMissedAfter == nil)
    }

    @Test func transcriptShowsTheVersionThatRecordedTheMeeting() {
        let meeting = Meeting(id: "v", title: "Sync", app: "Zoom", startedAt: start, recordedOn: "mac", recordedWith: "Still 2.0.5 (1)")

        let header = Transcript(phrases: []).markdown(for: meeting).split(separator: "\n")[1]

        #expect(header.hasSuffix(" · Zoom · Still 2.0.5 (1)"))
    }

    @Test func completedTranscriptKeepsTheVersionThatTranscribedIt() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        let meeting = Meeting(id: "t", title: "Sync", app: "Zoom", startedAt: start, endedAt: start, recordedOn: "mac", tracks: [Track(role: .me, file: "me.caf", startOffset: 0)])
        try library.create(meeting)
        let claim = try #require(try library.claimTranscription(of: meeting.id, token: UUID(), at: start))

        try library.completeTranscription(Transcript(phrases: [Phrase(speaker: "Me", start: 0, end: 1, text: "hi")], transcribedWith: "Still 2.0.5 (1) · asr · voices"), claim: claim)

        #expect(library.transcript(of: meeting.id)?.transcribedWith == "Still 2.0.5 (1) · asr · voices")
        #expect(library.markdown(of: meeting.id)?.contains("Transcribed with Still 2.0.5 (1) · asr · voices") == true)
    }
}
