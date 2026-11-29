import Foundation
import Testing
@testable import StillCore

@Suite struct LibraryTests {
    let library: Library
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        library = Library(root: root)
    }

    private func finished(_ id: String, minutesAgo: Double = 0) throws -> Meeting {
        let meeting = Meeting(
            id: id,
            title: "Sync",
            app: "Microsoft Teams",
            startedAt: start.addingTimeInterval(-minutesAgo * 60),
            endedAt: start,
            recordedOn: "mac",
            tracks: [Track(role: .me, file: "me.m4a", startOffset: 0)]
        )
        try library.create(meeting)
        return meeting
    }

    @Test func listsMeetingsNewestFirst() throws {
        _ = try finished("old", minutesAgo: 60)
        _ = try finished("new", minutesAgo: 5)

        #expect(library.meetings().map(\.id) == ["new", "old"])
    }

    @Test func keepsCuesInTheOrderTheyArrived() throws {
        let meeting = try finished("cues")
        let writer = try library.cueWriter(for: meeting.id)
        writer.append(Cue(name: "Anna", start: 1, end: 2, text: "hi", source: .teamsCaptions))
        writer.append(Cue(name: "Bob", start: 3, end: 4, source: .meetCaptions))

        #expect(library.cues(of: meeting.id).map(\.name) == ["Anna", "Bob"])
    }

    @Test func transcribedMeetingsAreNoLongerPending() throws {
        let done = try finished("done")
        _ = try finished("waiting")
        try library.save(Transcript(phrases: [Phrase(speaker: "Me", start: 0, end: 1, text: "hi")]), of: done)

        #expect(library.untranscribed(by: "mac", at: start).map(\.id) == ["waiting"])
        #expect(library.markdown(of: done.id)?.contains("**[00:00:00] Me:** hi") == true)
    }

    @Test func meetingInProgressIsNotPending() throws {
        try library.create(Meeting(id: "live", title: "Live", app: "Zoom", startedAt: start, recordedOn: "mac", tracks: [Track(role: .me, file: "me.m4a", startOffset: 0)]))

        #expect(library.untranscribed(by: "mac", at: start).isEmpty)
    }

    @Test func anotherDevicesFreshLeaseHidesTheMeetingUntilItGoesStale() throws {
        let meeting = try finished("leased")
        try library.lease(meeting.id, to: "other-mac", at: start)

        #expect(library.untranscribed(by: "mac", at: start.addingTimeInterval(60)).isEmpty)
        #expect(library.untranscribed(by: "other-mac", at: start.addingTimeInterval(60)).map(\.id) == ["leased"])
        #expect(library.untranscribed(by: "mac", at: start.addingTimeInterval(Library.staleLease + 1)).map(\.id) == ["leased"])
    }

    @Test func rejectsIDsThatLeaveTheLibrary() {
        #expect(throws: LibraryError.invalidMeetingID("../secrets")) { try library.meeting("../secrets") }
        #expect(throws: LibraryError.invalidMeetingID("A")) { try library.meeting("A") }
    }

    @Test func generatedIDsAreValid() {
        #expect(Library.isValid(Meeting.makeID(startedAt: start, app: "Microsoft Teams")))
    }
}
