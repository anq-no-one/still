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

        #expect(library.untranscribed(at: start).map(\.id) == ["waiting"])
        #expect(library.markdown(of: done.id)?.contains("**[00:00:00] Me:** hi") == true)
    }

    @Test func meetingInProgressIsNotPending() throws {
        try library.create(Meeting(id: "live", title: "Live", app: "Zoom", startedAt: start, recordedOn: "mac", tracks: [Track(role: .me, file: "me.m4a", startOffset: 0)]))

        #expect(library.untranscribed(at: start).isEmpty)
    }

    @Test func oneWorkerHoldsTheClaimEvenWhenBothWorkersAlreadySelectedTheMeeting() throws {
        let meeting = try finished("leased")
        let first = UUID()
        let second = UUID()
        #expect(library.untranscribed(at: start).map(\.id) == [meeting.id])
        let firstClaim = try #require(try library.claimTranscription(of: meeting.id, token: first, at: start))
        #expect(try library.claimTranscription(of: meeting.id, token: second, at: start) == nil)
        #expect(library.untranscribed(at: start.addingTimeInterval(60)).isEmpty)

        let later = start.addingTimeInterval(Library.staleLease + 1)
        let secondClaim = try #require(try library.claimTranscription(of: meeting.id, token: second, at: later))
        library.releaseTranscriptionClaim(of: meeting.id, token: first)
        #expect(library.untranscribed(at: later).isEmpty)
        #expect(throws: LibraryError.expiredTranscriptionClaim) {
            try library.completeTranscription(Transcript(phrases: []), claim: firstClaim)
        }

        try library.completeTranscription(Transcript(phrases: []), claim: secondClaim)
        library.releaseTranscriptionClaim(of: meeting.id, token: second)
        #expect(library.transcript(of: meeting.id)?.phrases == [])
        #expect(library.untranscribed(at: later).isEmpty)
    }

    @Test func concurrentWorkersCanAcquireOnlyOneClaim() async throws {
        let meeting = try finished("concurrent")
        let count = try await withThrowingTaskGroup(of: Bool.self, returning: Int.self) { group in
            for _ in 0..<12 {
                group.addTask { try library.claimTranscription(of: meeting.id, at: start) != nil }
            }
            var successful = 0
            for try await acquired in group where acquired { successful += 1 }
            return successful
        }
        #expect(count == 1)
    }

    @Test func legacyEmptyTranscriptWaitsForVerifiedAudio() throws {
        let meeting = try finished("legacy-empty")
        try library.save(Transcript(phrases: []), of: meeting)

        #expect(library.transcript(of: meeting.id) == nil)
        #expect(library.markdown(of: meeting.id) == nil)
        #expect(library.untranscribed(at: start).map(\.id) == [meeting.id])
    }

    @Test func lostAudioHasItsOwnStatus() {
        var meeting = Meeting(id: "lost", title: "Test", app: "In person", startedAt: start, recordedOn: "phone")
        #expect(MeetingStatus(meeting: meeting, transcript: nil) == .recording)
        meeting.close(at: start, audioReadable: false)
        #expect(MeetingStatus(meeting: meeting, transcript: nil) == .audioLost)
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
        #expect(library.untranscribed(at: start.addingTimeInterval(Library.staleLease)).isEmpty)
    }

    @Test func manualRecordingsAreNotTitledCallCall() {
        #expect(CallApp.manual.meetingTitle(at: start).hasPrefix("Call, "))
        #expect(CallApp.teams.meetingTitle(at: start).hasPrefix("Microsoft Teams call, "))
    }
    @Test func recoversAudioWhenRecordingStoppedBeforeRegisteringItsTracks() throws {
        let meeting = Meeting(id: "interrupted-start", title: "Call", app: "Zoom", startedAt: start, recordedOn: "mac")
        try library.create(meeting)
        let audio = library.root.appending(path: "interrupted-start/me.caf")
        try Data([1]).write(to: audio)
        for file in [audio, library.root.appending(path: "interrupted-start/meeting.json")] {
            try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: file.path)
        }

        #expect(library.recoverInterrupted(at: start.addingTimeInterval(30)) { $0 == audio }.isEmpty)
        let recovered = library.recoverInterrupted(at: start.addingTimeInterval(180)) { $0.standardizedFileURL == audio.standardizedFileURL }

        #expect(recovered == [meeting.id])
        #expect(try library.meeting(meeting.id).tracks == [Track(role: .me, file: "me.caf", startOffset: 0)])
    }

    @Test func keepsReadableTracksWhenASecondTrackRemainsUnavailable() throws {
        let mic = Track(role: .me, file: "me.caf", startOffset: 0)
        let remote = Track(role: .others, file: "others.caf", startOffset: 0)
        let meeting = Meeting(id: "partial", title: "Call", app: "Zoom", startedAt: start, recordedOn: "mac", tracks: [mic, remote])
        try library.create(meeting)
        let audio = try library.audio(of: mic, in: meeting)
        try Data([1]).write(to: audio)
        let unreadable = try library.audio(of: remote, in: meeting)
        try Data([1]).write(to: unreadable)
        for file in [audio, unreadable, library.root.appending(path: "partial/meeting.json")] {
            try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: file.path)
        }

        #expect(library.recoverInterrupted(at: start.addingTimeInterval(180)) { $0 == audio }.isEmpty)
        let recovered = library.recoverInterrupted(at: start.addingTimeInterval(Library.staleLease)) { $0 == audio }

        #expect(recovered == [meeting.id])
        let closed = try library.meeting(meeting.id)
        #expect(closed.tracks == [mic])
        #expect(!closed.audioLost)
        #expect(library.untranscribed(at: start).map(\.id) == [meeting.id])
    }

    @Test func staysOpenWhileADeclaredTrackHasNotArrived() throws {
        let tracks = [Track(role: .me, file: "me.caf", startOffset: 0), Track(role: .others, file: "others.caf", startOffset: 0)]
        let meeting = Meeting(id: "syncing", title: "Call", app: "Zoom", startedAt: start, recordedOn: "mac", tracks: tracks)
        try library.create(meeting)
        let mic = try library.audio(of: tracks[0], in: meeting)
        try Data([1]).write(to: mic)
        for file in [mic, library.root.appending(path: "syncing/meeting.json")] {
            try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: file.path)
        }
        let later = start.addingTimeInterval(Library.staleLease)
        let exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }

        #expect(library.recoverInterrupted(at: later, canRead: exists).isEmpty)
        #expect(try library.meeting(meeting.id) == meeting)

        let remote = try library.audio(of: tracks[1], in: meeting)
        try Data([1]).write(to: remote)
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: remote.path)

        #expect(library.recoverInterrupted(at: later, canRead: exists) == [meeting.id])
        #expect(try library.meeting(meeting.id).tracks == tracks)
    }

    @Test func canonicalTranscriptIsReadableWhenMarkdownExportFails() throws {
        let meeting = try finished("no-export")
        let path = library.root.appending(path: "no-export/transcript.md")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        let transcript = Transcript(phrases: [Phrase(speaker: "Me", start: 0, end: 1, text: "hello")])

        #expect((try? library.save(transcript, of: meeting)) != nil)
        #expect(library.markdown(of: meeting.id) == transcript.markdown(for: meeting))
    }

}
