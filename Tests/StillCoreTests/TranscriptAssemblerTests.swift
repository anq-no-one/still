import Testing
@testable import StillCore

private func words(_ text: String, from start: Double, step: Double = 0.4) -> [Word] {
    text.split(separator: " ").enumerated().map { index, token in
        Word(text: String(token), start: start + Double(index) * step, end: start + Double(index) * step + 0.3)
    }
}

private func cue(_ name: String, _ start: Double, _ end: Double, source: Cue.Source = .teamsCaptions) -> Cue {
    Cue(name: name, start: start + 1, end: end + 1, source: source)
}

@Suite struct TranscriptAssemblerTests {
    let assembler = TranscriptAssembler()

    @Test func namesEachRemoteVoiceFromCaptions() {
        let others = TrackRecognition(
            role: .others,
            words: words("hello from anna", from: 0) + words("and bob here", from: 5),
            turns: [Turn(voice: 0, start: 0, end: 1.2), Turn(voice: 1, start: 5, end: 6.2)]
        )
        let transcript = assembler.transcript(of: [others], cues: [cue("Anna", 0, 1.2), cue("Bob", 5, 6.2)])

        #expect(transcript.phrases.map(\.speaker) == ["Anna", "Bob"])
        #expect(transcript.phrases.map(\.text) == ["hello from anna", "and bob here"])
    }

    @Test func voiceKeepsItsNameWhereCaptionsAreMissing() {
        let others = TrackRecognition(
            role: .others,
            words: words("first point", from: 0) + words("second point", from: 10),
            turns: [Turn(voice: 3, start: 0, end: 1), Turn(voice: 3, start: 10, end: 11)]
        )
        let transcript = assembler.transcript(of: [others], cues: [cue("Anna", 0, 1)])

        #expect(transcript.phrases.map(\.speaker) == ["Anna", "Anna"])
    }

    @Test func speechThatDiarizationMissedBelongsToTheOnlyOtherVoice() {
        let words = words("hello there", from: 0) + words("bye", from: 20)
        let alone = TrackRecognition(role: .others, words: words, turns: [Turn(voice: 0, start: 0, end: 1)])
        let group = TrackRecognition(role: .others, words: words, turns: [Turn(voice: 0, start: 0, end: 0.35), Turn(voice: 1, start: 0.4, end: 1)])

        #expect(assembler.transcript(of: [alone], cues: []).phrases.map(\.speaker) == ["Speaker 1", "Speaker 1"])
        #expect(assembler.transcript(of: [group], cues: []).phrases.map(\.speaker) == ["Speaker 1", "Speaker 2", "Others"])
    }

    @Test func captionNameWinsWhenDiarizationMergesTwoPeople() {
        let others = TrackRecognition(
            role: .others,
            words: words("anna talks", from: 0) + words("bob answers", from: 4),
            turns: [Turn(voice: 0, start: 0, end: 5)]
        )
        let transcript = assembler.transcript(of: [others], cues: [cue("Anna", 0, 0.8), cue("Bob", 4, 4.8)])

        #expect(transcript.phrases.map(\.speaker) == ["Anna", "Bob"])
    }

    @Test func newVoiceStartsANewPhraseEvenWithoutAPause() {
        let others = TrackRecognition(
            role: .others,
            words: words("are we done", from: 0) + words("not yet", from: 1.2),
            turns: [Turn(voice: 0, start: 0, end: 1.1), Turn(voice: 1, start: 1.15, end: 2)]
        )
        let transcript = assembler.transcript(of: [others], cues: [])

        #expect(transcript.phrases.map(\.text) == ["are we done", "not yet"])
        #expect(transcript.phrases.map(\.speaker) == ["Speaker 1", "Speaker 2"])
    }

    @Test func voiceWithMixedCaptionNamesStaysUnnamedWhereNoCaptionCovers() {
        let others = TrackRecognition(
            role: .others,
            words: words("one", from: 0) + words("two", from: 3) + words("three", from: 6) + words("four", from: 9),
            turns: [Turn(voice: 0, start: 0, end: 10)]
        )
        let cues = [cue("Anna", 0, 0.3), cue("Bob", 3, 3.3), cue("Carol", 6, 6.3)]
        let transcript = assembler.transcript(of: [others], cues: cues)

        #expect(transcript.phrases.map(\.speaker) == ["Anna", "Bob", "Carol", "Speaker 1"])
    }

    @Test func numbersUnnamedVoicesInOrderOfFirstSpeech() {
        let room = TrackRecognition(
            role: .room,
            words: words("one", from: 0) + words("two", from: 3) + words("three", from: 6),
            turns: [Turn(voice: 7, start: 0, end: 0.5), Turn(voice: 2, start: 3, end: 3.5), Turn(voice: 7, start: 6, end: 6.5)]
        )
        let transcript = assembler.transcript(of: [room], cues: [])

        #expect(transcript.phrases.map(\.speaker) == ["Speaker 1", "Speaker 2", "Speaker 1"])
    }

    @Test func ownerTakesTheCaptionNameThatMatchesTheMicrophone() {
        let me = TrackRecognition(role: .me, words: words("let me share my screen now", from: 0))
        let others = TrackRecognition(
            role: .others,
            words: words("sure go ahead", from: 6),
            turns: [Turn(voice: 0, start: 6, end: 7)]
        )
        let cues = [cue("Andrii Drobiazko", 0, 2.3), cue("Anna", 6, 7)]
        let transcript = assembler.transcript(of: [me, others], cues: cues)

        #expect(transcript.phrases.map(\.speaker) == ["Andrii Drobiazko", "Anna"])
    }

    @Test func remoteVoiceTalkingOverTheOwnerNeverTakesTheOwnersName() {
        let me = TrackRecognition(role: .me, words: words("let me explain the plan", from: 0, step: 0.7))
        let others = TrackRecognition(role: .others, words: words("sorry go on", from: 2), turns: [Turn(voice: 0, start: 2, end: 3)])
        let transcript = assembler.transcript(of: [me, others], cues: [cue("Andrii", 0, 3.1)])

        #expect(transcript.phrases.map(\.speaker) == ["Andrii", "Speaker 1"])
    }

    @Test func ownerIsMeWithoutCaptionsAndAConfiguredNameWins() {
        let me = TrackRecognition(role: .me, words: words("hello", from: 0))

        #expect(assembler.transcript(of: [me], cues: []).phrases.first?.speaker == "Me")
        #expect(assembler.transcript(of: [me], cues: [], ownerName: "Andrii").phrases.first?.speaker == "Andrii")
    }

    @Test func dropsMicrophoneEchoOfRemoteSpeech() {
        let others = TrackRecognition(role: .others, words: words("the deadline moves to friday", from: 0), turns: [Turn(voice: 0, start: 0, end: 2)])
        let me = TrackRecognition(role: .me, words: words("the deadline moves to friday", from: 0.2) + words("okay thanks", from: 6))
        let transcript = assembler.transcript(of: [me, others], cues: [])

        #expect(transcript.phrases.map(\.text) == ["the deadline moves to friday", "okay thanks"])
        #expect(transcript.phrases.map(\.speaker) == ["Speaker 1", "Me"])
    }

    @Test func wordsBetweenDiarizedTurnsStayWithTheirSpeaker() {
        let middle = TrackRecognition(role: .others, words: words("so it is not really a bug", from: 0),
                                      turns: [Turn(voice: 0, start: 0, end: 0.3), Turn(voice: 0, start: 2.4, end: 2.7)])
        let leading = TrackRecognition(role: .others, words: words("um so yes", from: 0, step: 0.8),
                                       turns: [Turn(voice: 0, start: 1.6, end: 1.9)])

        #expect(assembler.transcript(of: [middle], cues: []).phrases.map(\.text) == ["so it is not really a bug"])
        #expect(assembler.transcript(of: [leading], cues: []).phrases.map(\.speaker) == ["Speaker 1"])
    }

    @Test func joinsOneSpeakersFragmentsIntoOneTurn() {
        let me = TrackRecognition(role: .me, words: words("first. second", from: 0, step: 0.7) + words("third", from: 5))
        let transcript = assembler.transcript(of: [me], cues: [])

        #expect(transcript.phrases.map(\.text) == ["first. second third"])
        #expect(transcript.phrases.first?.end == 5.3)
    }

    @Test func startsANewTurnAfterALongPause() {
        let me = TrackRecognition(role: .me, words: words("before", from: 0) + words("after", from: 20))

        #expect(assembler.transcript(of: [me], cues: []).phrases.map(\.text) == ["before", "after"])
    }

    @Test func aShortInterjectionDoesNotCutASentence() {
        let me = TrackRecognition(role: .me, words: words("we can ship", from: 0) + words("it on friday", from: 3))
        let others = TrackRecognition(role: .others, words: words("mm-hmm", from: 1.5), turns: [Turn(voice: 0, start: 1.5, end: 1.8)])

        #expect(assembler.transcript(of: [me, others], cues: []).phrases.map(\.text) == ["we can ship it on friday", "mm-hmm"])
    }

    @Test func aRealAnswerKeepsTheOrderOfTheTalk() {
        let me = TrackRecognition(role: .me, words: words("can we ship", from: 0) + words("great then", from: 3))
        let others = TrackRecognition(role: .others, words: words("yes on friday", from: 1.4), turns: [Turn(voice: 0, start: 1.4, end: 2.5)])

        #expect(assembler.transcript(of: [me, others], cues: []).phrases.map(\.text) == ["can we ship", "yes on friday", "great then"])
    }

    @Test func neverJoinsSpeechOfUnidentifiedPeople() {
        let others = TrackRecognition(role: .others, words: words("done", from: 0) + words("thanks", from: 2))

        #expect(assembler.transcript(of: [others], cues: []).phrases.map(\.text) == ["done", "thanks"])
    }

    @Test func keepsAVeryLongMonologueInParts() {
        let speech = (0..<30).flatMap { words("part", from: Double($0) * 5) }
        let me = TrackRecognition(role: .me, words: speech)

        #expect(assembler.transcript(of: [me], cues: []).phrases.map(\.start) == [0, 90])
    }

    @Test func remoteSpeechWithoutDiarizationIsOthersUnlessCaptioned() {
        let others = TrackRecognition(role: .others, words: words("hi", from: 0) + words("there", from: 5))
        let transcript = assembler.transcript(of: [others], cues: [cue("Bob", 5, 5.3)])

        #expect(transcript.phrases.map(\.speaker) == ["Others", "Bob"])
    }

    @Test func mergesTracksInTimeOrder() {
        let me = TrackRecognition(role: .me, words: words("question", from: 2))
        let others = TrackRecognition(role: .others, words: words("intro", from: 0) + words("answer", from: 4), turns: [Turn(voice: 0, start: 0, end: 5)])
        let transcript = assembler.transcript(of: [me, others], cues: [])

        #expect(transcript.phrases.map(\.text) == ["intro", "question", "answer"])
    }
    @Test func keepsDistinctSpeakersInOneDiarizationTurn() {
        let remote = TrackRecognition(role: .others, words: words("hello", from: 1) + words("goodbye", from: 1.4),
                                      turns: [Turn(voice: 0, start: 1, end: 2)])
        let transcript = assembler.transcript(of: [remote], cues: [cue("Anna", 1, 1.3), cue("Bob", 1.4, 1.7)])

        #expect(transcript.phrases.map(\.speaker) == ["Anna", "Bob"])
        #expect(transcript.phrases.map(\.text) == ["hello", "goodbye"])
    }

    @Test func keepsASeparateMicrophoneReplyThatRepeatsARemoteWord() {
        let remote = TrackRecognition(role: .others, words: words("Yes", from: 0))
        let me = TrackRecognition(role: .me, words: words("Yes", from: 1))

        #expect(assembler.transcript(of: [remote, me], cues: []).phrases.map(\.speaker) == ["Others", "Me"])
    }

}
