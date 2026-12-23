import Testing
@testable import StillCore

@Suite struct CaptionTrackerTests {
    @Test func captionBecomesACueWhenItLeavesTheScreen() {
        var tracker = CaptionTracker(source: .teamsCaptions)

        #expect(tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "Hello")], at: 10).isEmpty)
        #expect(tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "Hello everyone")], at: 12).isEmpty)
        let cues = tracker.observe([CaptionRow(id: "2", speaker: "Bob", text: "Hi")], at: 13)

        #expect(cues == [Cue(name: "Anna", start: 10, end: 12, text: "Hello everyone", source: .teamsCaptions)])
    }

    @Test func captionThatStopsChangingSettlesAndIsNeverReopened() {
        var tracker = CaptionTracker(source: .meetCaptions, settleAfter: 6)
        let row = CaptionRow(id: "1", speaker: "Anna", text: "Done.")
        _ = tracker.observe([row], at: 0)

        #expect(tracker.observe([row], at: 5).isEmpty)
        #expect(tracker.observe([row], at: 6).map(\.name) == ["Anna"])
        #expect(tracker.observe([row], at: 7).isEmpty)
        #expect(tracker.finish().isEmpty)
    }

    @Test func meetCaptionThatGrowsAfterAPauseNamesTheSpeakerAgain() {
        var tracker = CaptionTracker(source: .meetCaptions, settleAfter: 6)
        _ = tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "First.")], at: 0)
        _ = tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "First.")], at: 6)

        _ = tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "First. Second")], at: 60)
        _ = tracker.observe([CaptionRow(id: "1", speaker: "Anna", text: "First. Second point.")], at: 63)

        #expect(tracker.finish() == [Cue(name: "Anna", start: 60, end: 63, text: "First. Second point.", source: .meetCaptions)])
    }

    @Test func finishClosesEverythingStillOnScreenInOrder() {
        var tracker = CaptionTracker(source: .teamsCaptions)
        _ = tracker.observe([CaptionRow(id: "a", speaker: "Anna", text: "One"), CaptionRow(id: "b", speaker: "Bob", text: "Two")], at: 1)

        #expect(tracker.finish().map(\.name) == ["Anna", "Bob"])
    }

    @Test func rowsWithoutASpeakerAreIgnored() {
        var tracker = CaptionTracker(source: .teamsCaptions)
        _ = tracker.observe([CaptionRow(id: "a", speaker: "", text: "Who?")], at: 1)

        #expect(tracker.finish().isEmpty)
    }
    @Test func unchangedCaptionNamesTheSpeakerInTheTranscript() {
        var tracker = CaptionTracker(source: .meetCaptions)
        let row = CaptionRow(id: "1", speaker: "Anna", text: "Hello")
        _ = tracker.observe([row], at: 10)
        _ = tracker.observe([row], at: 11)
        let cues = tracker.observe([], at: 12)
        let remote = TrackRecognition(role: .others, words: [Word(text: "Hello", start: 8.9, end: 9.4)])

        #expect(TranscriptAssembler().transcript(of: [remote], cues: cues).speakers == ["Anna"])
    }

}
