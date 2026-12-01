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

    @Test func closesQuietInterruptedRecordingsOnly() throws {
        for id in ["quiet", "live", "unreadable"] {
            try library.create(Meeting(id: id, title: "Sync", app: "Teams", startedAt: start, recordedOn: "mac",
                                       tracks: [Track(role: .me, file: "me.caf", startOffset: 0)]))
            try Data([1]).write(to: library.root.appending(path: "\(id)/me.caf"))
        }
        let written = start.addingTimeInterval(600)
        for id in ["quiet", "unreadable"] {
            try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: library.root.appending(path: "\(id)/me.caf").path)
            try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: library.root.appending(path: "\(id)/meeting.json").path)
        }
        let now = written.addingTimeInterval(300)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: library.root.appending(path: "live/me.caf").path)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: library.root.appending(path: "live/meeting.json").path)

        let recovered = library.recoverInterrupted(at: now) { $0.path.contains("/quiet/") || $0.path.contains("/live/") }

        #expect(recovered == ["quiet"])
        #expect(try library.meeting("quiet").endedAt == written)
        #expect(try library.meeting("live").endedAt == nil)
        #expect(try library.meeting("unreadable").endedAt == nil)
    }

    @Test func closesUnreadableRecordingsAsLostOnceStale() throws {
        let meeting = Meeting(id: "lost", title: "Sync", app: "Teams", startedAt: start, recordedOn: "mac",
                              tracks: [Track(role: .me, file: "me.caf", startOffset: 0)])
        try library.create(meeting)
        try Data([1]).write(to: library.root.appending(path: "lost/me.caf"))
        for name in ["me.caf", "meeting.json"] {
            try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: library.root.appending(path: "lost/\(name)").path)
        }

        let early = library.recoverInterrupted(at: start.addingTimeInterval(Library.staleLease - 1)) { _ in false }
        let late = library.recoverInterrupted(at: start.addingTimeInterval(Library.staleLease)) { _ in false }

        #expect(early.isEmpty)
        #expect(late == ["lost"])
        #expect(try library.meeting("lost").audioLost)
        #expect(try library.meeting("lost").endedAt == start)
        #expect(library.untranscribed(by: "mac", at: start.addingTimeInterval(Library.staleLease)).isEmpty)
    }

    @Test func manualRecordingsAreNotTitledCallCall() {
        #expect(CallApp.manual.meetingTitle(at: start).hasPrefix("Call, "))
        #expect(CallApp.teams.meetingTitle(at: start).hasPrefix("Microsoft Teams call, "))
    }
}
