import AVFoundation
import Foundation
import StillCore
import StillEngine
import Testing

@Suite struct MeetingTranscriberTests {
    private struct Recognizer: SpeechRecognizer {
        let model = "words-v1"
        func words(in audio: URL) async throws -> [Word] {
            [Word(text: audio.deletingPathExtension().lastPathComponent, start: 0, end: 0.1)]
        }
    }

    private struct Separator: VoiceSeparator {
        let model = "voices-v1"
        func turns(in audio: URL) async throws -> [Turn] { [] }
    }

    @Test func waitsForEveryTrackBeforeCompletingTheTranscript() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-engine-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        let microphone = Track(role: .me, file: "microphone.caf", startOffset: 0)
        let remote = Track(role: .others, file: "remote.caf", startOffset: 1)
        let meeting = Meeting(id: "test", title: "Test", app: "Zoom", startedAt: .now, endedAt: .now, recordedOn: "mac", tracks: [microphone, remote])
        try library.create(meeting)

        let transcriber = MeetingTranscriber(recognizer: Recognizer(), separator: Separator())
        try writeAudio(to: library.audio(of: microphone, in: meeting))

        await #expect(throws: TranscriptionInputError.unavailableAudio) {
            _ = try await transcriber.transcribe(meeting, in: library, by: "Still 9.9 (1)")
        }

        try writeAudio(to: library.audio(of: remote, in: meeting))
        let transcript = try await transcriber.transcribe(meeting, in: library, by: "Still 9.9 (1)")
        #expect(transcript.phrases.map(\.text) == ["microphone", "remote"])
        #expect(transcript.phrases.map(\.start) == [0, 1])
    }

    @Test func transcriptNamesTheAppAndModelsThatMadeIt() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-engine-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        let microphone = Track(role: .me, file: "microphone.caf", startOffset: 0)
        let meeting = Meeting(id: "named", title: "Test", app: "Zoom", startedAt: .now, endedAt: .now, recordedOn: "mac", tracks: [microphone])
        try library.create(meeting)
        try writeAudio(to: library.audio(of: microphone, in: meeting))

        let transcript = try await MeetingTranscriber(recognizer: Recognizer(), separator: Separator())
            .transcribe(meeting, in: library, by: "Still 9.9 (1)")

        #expect(transcript.transcribedWith == "Still 9.9 (1) · words-v1 · voices-v1")
    }

    @Test func correctsTermsFromTheGlossaryOfTheLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-engine-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        let microphone = Track(role: .me, file: "microphone.caf", startOffset: 0)
        let meeting = Meeting(id: "terms", title: "Test", app: "Zoom", startedAt: .now, endedAt: .now, recordedOn: "mac", tracks: [microphone])
        try library.create(meeting)
        try writeAudio(to: library.audio(of: microphone, in: meeting))
        let glossary = try library.editableGlossary()
        try Data((Glossary.template + "Mic = microphone\n").utf8).write(to: glossary)

        let transcript = try await MeetingTranscriber(recognizer: Recognizer(), separator: Separator())
            .transcribe(meeting, in: library, by: "Still 9.9 (1)")

        #expect(transcript.phrases.map(\.text) == ["Mic"])
        #expect(library.meetings().map(\.id) == ["terms"])
    }

    private struct LongSpeech: VoiceSeparator {
        let model = "voices-v1"
        let end: TimeInterval
        func turns(in audio: URL) async throws -> [Turn] { [Turn(voice: 0, start: 0, end: end)] }
    }

    @Test(arguments: [(40.0, true), (5.0, false)])
    func warnsOnlyWhenSpeechContinuesLongAfterTheLastWord(speechEnd: TimeInterval, warns: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "still-engine-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        let remote = Track(role: .others, file: "remote.caf", startOffset: 1)
        let meeting = Meeting(id: "coverage", title: "Test", app: "Zoom", startedAt: .now, endedAt: .now, recordedOn: "mac", tracks: [remote])
        try library.create(meeting)
        try writeAudio(to: library.audio(of: remote, in: meeting))
        let claim = try #require(try library.claimTranscription(of: meeting.id, token: UUID(), at: .now))

        let transcript = try await MeetingTranscriber(recognizer: Recognizer(), separator: LongSpeech(end: speechEnd))
            .transcribe(meeting, in: library, by: "Still 9.9 (1)")
        try library.completeTranscription(transcript, claim: claim)

        let markdown = try #require(library.markdown(of: meeting.id))
        #expect(markdown.contains("Warning: Still may have missed speech after 00:00:01.") == warns)
    }

    private func writeAudio(to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600))
        buffer.frameLength = 1_600
        for index in 0..<Int(buffer.frameLength) { buffer.floatChannelData?[0][index] = 0.25 }
        try file.write(from: buffer)
        file.close()
    }
}
