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

    @Test func transcriptShowsTheVersionThatRecordedTheMeeting() {
        let meeting = Meeting(id: "v", title: "Sync", app: "Zoom", startedAt: start, recordedOn: "mac", recordedWith: "Still 2.0.5 (1)")

        let header = Transcript(phrases: []).markdown(for: meeting).split(separator: "\n")[1]

        #expect(header.hasSuffix(" · Zoom · Still 2.0.5 (1)"))
    }
}
