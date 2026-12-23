import Foundation

public struct Word: Codable, Sendable, Equatable {
    public let text: String
    public let start: TimeInterval
    public let end: TimeInterval

    public init(text: String, start: TimeInterval, end: TimeInterval) {
        self.text = text
        self.start = start
        self.end = end
    }

    public func shifted(by offset: TimeInterval) -> Word {
        Word(text: text, start: start + offset, end: end + offset)
    }
}

public struct Turn: Codable, Sendable, Equatable {
    public let voice: Int
    public let start: TimeInterval
    public let end: TimeInterval

    public init(voice: Int, start: TimeInterval, end: TimeInterval) {
        self.voice = voice
        self.start = start
        self.end = end
    }

    public func shifted(by offset: TimeInterval) -> Turn {
        Turn(voice: voice, start: start + offset, end: end + offset)
    }
}

public struct TrackRecognition: Sendable, Equatable {
    public let role: Track.Role
    public let words: [Word]
    public let turns: [Turn]

    public init(role: Track.Role, words: [Word], turns: [Turn] = []) {
        self.role = role
        self.words = words
        self.turns = turns
    }
}

public struct Phrase: Codable, Sendable, Equatable {
    public let speaker: String
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String

    public init(speaker: String, start: TimeInterval, end: TimeInterval, text: String) {
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct Transcript: Codable, Sendable, Equatable {
    public let phrases: [Phrase]
    public let transcribedWith: String?
    public let speechMissedAfter: TimeInterval?
    let verifiedInputs: Bool?

    public init(phrases: [Phrase], transcribedWith: String? = nil, speechMissedAfter: TimeInterval? = nil) {
        self.init(phrases: phrases, transcribedWith: transcribedWith, speechMissedAfter: speechMissedAfter, verifiedInputs: nil)
    }

    init(phrases: [Phrase], transcribedWith: String?, speechMissedAfter: TimeInterval?, verifiedInputs: Bool?) {
        self.phrases = phrases
        self.transcribedWith = transcribedWith
        self.speechMissedAfter = speechMissedAfter
        self.verifiedInputs = verifiedInputs
    }

    func verified() -> Transcript {
        Transcript(phrases: phrases, transcribedWith: transcribedWith, speechMissedAfter: speechMissedAfter, verifiedInputs: true)
    }

    public var speakers: [String] {
        var seen = Set<String>()
        return phrases.compactMap { seen.insert($0.speaker).inserted ? $0.speaker : nil }
    }

    public func markdown(for meeting: Meeting) -> String {
        var lines = ["# \(meeting.title)", ""]
        let date = meeting.startedAt.formatted(date: .long, time: .shortened)
        lines.append(([date, meeting.app] + [meeting.recordedWith].compactMap { $0 }).joined(separator: " · "))
        if !speakers.isEmpty {
            lines.append("Speakers: \(speakers.joined(separator: ", "))")
        }
        if let transcribedWith {
            lines.append("Transcribed with \(transcribedWith)")
        }
        if let speechMissedAfter {
            lines.append("Warning: Still may have missed speech after \(Self.clock(speechMissedAfter)).")
        }
        lines.append("")
        for phrase in phrases {
            lines.append("**[\(Self.clock(phrase.start))] \(phrase.speaker):** \(phrase.text)")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
}
