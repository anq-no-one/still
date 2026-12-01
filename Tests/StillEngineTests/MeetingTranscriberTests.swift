import AVFoundation
import Foundation
import StillCore
import StillEngine
import Testing

@Suite struct MeetingTranscriberTests {
    private struct Recognizer: SpeechRecognizer {
        func words(in audio: URL) async throws -> [Word] {
            [Word(text: audio.deletingPathExtension().lastPathComponent, start: 0, end: 0.1)]
        }
    }

    private struct Separator: VoiceSeparator {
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
            _ = try await transcriber.transcribe(meeting, in: library)
        }

        try writeAudio(to: library.audio(of: remote, in: meeting))
        let transcript = try await transcriber.transcribe(meeting, in: library)
        #expect(transcript.phrases.map(\.text) == ["microphone", "remote"])
        #expect(transcript.phrases.map(\.start) == [0, 1])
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
