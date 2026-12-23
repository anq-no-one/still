import AVFoundation
import FluidAudio
import Foundation
import StillCore

public protocol SpeechRecognizer: Sendable {
    var model: String { get }
    func words(in audio: URL) async throws -> [Word]
}

public protocol VoiceSeparator: Sendable {
    var model: String { get }
    func turns(in audio: URL) async throws -> [Turn]
}

public enum TranscriptionInputError: Error, Equatable {
    case unavailableAudio
}

public struct MeetingTranscriber: Sendable {
    private let recognizer: any SpeechRecognizer
    private let separator: any VoiceSeparator
    private let assembler: TranscriptAssembler

    public init(recognizer: any SpeechRecognizer, separator: any VoiceSeparator, assembler: TranscriptAssembler = TranscriptAssembler()) {
        self.recognizer = recognizer
        self.separator = separator
        self.assembler = assembler
    }

    public func transcribe(_ meeting: Meeting, in library: Library, by app: String) async throws -> Transcript {
        let inputs = try meeting.tracks.map { track in
            (track, try library.audio(of: track, in: meeting))
        }
        guard !inputs.isEmpty else { throw TranscriptionInputError.unavailableAudio }
        for (_, url) in inputs {
            guard let audio = try? AVAudioFile(forReading: url), audio.length > 0 else {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                throw TranscriptionInputError.unavailableAudio
            }
        }
        var recognitions: [TrackRecognition] = []
        var missed: [TimeInterval] = []
        for (track, audio) in inputs {
            let words = try await recognizer.words(in: audio).map { $0.shifted(by: track.startOffset) }
            let turns = track.role == .me || words.isEmpty
                ? []
                : try await separator.turns(in: audio).map { $0.shifted(by: track.startOffset) }
            recognitions.append(TrackRecognition(role: track.role, words: words, turns: turns))
            if let lastWord = words.map(\.end).max(),
               turns.reduce(0, { $0 + max(0, $1.end - max($1.start, lastWord)) }) > 30 {
                missed.append(lastWord)
            }
        }
        let phrases = assembler.transcript(of: recognitions, cues: library.cues(of: meeting.id), ownerName: meeting.ownerName).phrases
        return Transcript(
            phrases: library.glossary().corrected(phrases),
            transcribedWith: [app, recognizer.model, separator.model].joined(separator: " · "),
            speechMissedAfter: missed.min()
        )
    }
}

public actor ParakeetRecognizer: SpeechRecognizer {
    public nonisolated let model = "Parakeet TDT 0.6B v3"
    private var manager: AsrManager?

    public init() {}

    public func words(in audio: URL) async throws -> [Word] {
        let manager = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result: ASRResult
        do {
            result = try await manager.transcribe(audio, decoderState: &state)
        } catch ASRError.invalidAudioData {
            return []
        }
        return buildWordTimings(from: result.tokenTimings ?? []).map {
            Word(text: $0.word, start: $0.startTime, end: $0.endTime)
        }
    }

    private func loaded() async throws -> AsrManager {
        if let manager { return manager }
        let manager = AsrManager()
        try await manager.loadModels(try await AsrModels.downloadAndLoad(version: .v3))
        self.manager = manager
        return manager
    }
}

public struct PyannoteSeparator: VoiceSeparator {
    public let model = "pyannote community-1"
    public init() {}

    public func turns(in audio: URL) async throws -> [Turn] {
        let manager = OfflineDiarizerManager(config: OfflineDiarizerConfig())
        try await manager.prepareModels()
        let segments = try await manager.process(audio).segments
        var voices: [String: Int] = [:]
        return segments
            .sorted { $0.startTimeSeconds < $1.startTimeSeconds }
            .map { segment in
                let voice = voices[segment.speakerId] ?? voices.count
                voices[segment.speakerId] = voice
                return Turn(voice: voice, start: TimeInterval(segment.startTimeSeconds), end: TimeInterval(segment.endTimeSeconds))
            }
    }
}
