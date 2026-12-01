import Foundation

public struct TranscriptAssembler: Sendable {
    public var phraseGap: TimeInterval
    public var sentenceGap: TimeInterval
    public var longestPhrase: TimeInterval
    public var echoWindow: TimeInterval
    public var echoShare: Double
    public var naming: SpeakerNaming

    public init(
        phraseGap: TimeInterval = 0.9,
        sentenceGap: TimeInterval = 0.3,
        longestPhrase: TimeInterval = 30,
        echoWindow: TimeInterval = 1.5,
        echoShare: Double = 0.6,
        naming: SpeakerNaming = SpeakerNaming()
    ) {
        self.phraseGap = phraseGap
        self.sentenceGap = sentenceGap
        self.longestPhrase = longestPhrase
        self.echoWindow = echoWindow
        self.echoShare = echoShare
        self.naming = naming
    }

    public func transcript(of tracks: [TrackRecognition], cues: [Cue], ownerName: String? = nil) -> Transcript {
        let remoteWords = tracks.filter { $0.role == .others }.flatMap(\.words)
        let pieces = tracks.flatMap { track in
            split(track).filter { track.role != .me || !isEcho($0, of: remoteWords) }
        }

        let ownerSpans = pieces.filter { $0.role == .me }.map(\.span)
        let detectedOwner = naming.ownerName(among: cues, speaking: ownerSpans)
        let remoteCues = cues.filter { $0.name != detectedOwner }
        let labels = VoiceLabels(pieces: pieces, cues: remoteCues, naming: naming)
        let owner = ownerName ?? detectedOwner ?? "Me"

        let phrases = pieces
            .sorted { $0.span.start < $1.span.start }
            .map { piece in
                Phrase(
                    speaker: piece.role == .me ? owner : labels.label(for: piece),
                    start: piece.span.start,
                    end: piece.span.end,
                    text: piece.words.map(\.text).joined(separator: " ")
                )
            }
        return Transcript(phrases: phrases)
    }

    private func split(_ track: TrackRecognition) -> [Piece] {
        var pieces: [Piece] = []
        var current: [Word] = []
        var currentVoice: Int?

        func close() {
            if !current.isEmpty {
                pieces.append(Piece(role: track.role, voice: currentVoice, words: current))
            }
            current = []
        }

        for word in track.words.sorted(by: { $0.start < $1.start }) {
            let voice = Self.voice(of: word, in: track.turns)
            if let last = current.last, let first = current.first {
                let gap = word.start - last.end
                let endsSentence = last.text.last.map { ".?!…".contains($0) } ?? false
                if gap > phraseGap
                    || (voice != nil && currentVoice != nil && voice != currentVoice)
                    || (endsSentence && gap > sentenceGap)
                    || word.end - first.start > longestPhrase {
                    close()
                }
            }
            if current.isEmpty || currentVoice == nil { currentVoice = voice }
            current.append(word)
        }
        close()
        return pieces
    }

    private func isEcho(_ piece: Piece, of remote: [Word]) -> Bool {
        let tokens = piece.words.map { Self.normalized($0.text) }.filter { $0.count > 1 }
        guard !tokens.isEmpty else { return false }
        let nearby = Set(
            remote
                .filter { $0.end >= piece.span.start - echoWindow && $0.start <= piece.span.end + echoWindow }
                .map { Self.normalized($0.text) }
        )
        let repeated = tokens.filter(nearby.contains).count
        return Double(repeated) / Double(tokens.count) >= echoShare
    }

    private static func voice(of word: Word, in turns: [Turn]) -> Int? {
        let span = Span(start: word.start, end: word.end)
        let best = turns
            .map { (turn: $0, overlap: span.overlap(with: Span(start: $0.start, end: $0.end))) }
            .max { $0.overlap < $1.overlap }
        if let best, best.overlap > 0 { return best.turn.voice }
        let middle = (word.start + word.end) / 2
        return turns
            .map { (turn: $0, distance: min(abs($0.start - middle), abs($0.end - middle))) }
            .filter { $0.distance <= 1 }
            .min { $0.distance < $1.distance }?
            .turn.voice
    }

    static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

struct Piece {
    let role: Track.Role
    let voice: Int?
    let words: [Word]

    var span: Span {
        Span(start: words.first?.start ?? 0, end: words.last?.end ?? 0)
    }
}

private struct VoiceLabels {
    private let cues: [Cue]
    private let naming: SpeakerNaming
    private let named: [Int: String]
    private let numbered: [Int: String]

    init(pieces: [Piece], cues: [Cue], naming: SpeakerNaming) {
        self.cues = cues
        self.naming = naming

        let remote = pieces.filter { $0.role != .me }
        var spansByVoice: [Int: [Span]] = [:]
        var order: [Int] = []
        for piece in remote {
            guard let voice = piece.voice else { continue }
            if spansByVoice[voice] == nil { order.append(voice) }
            spansByVoice[voice, default: []].append(piece.span)
        }
        let named = naming.voiceNames(spansByVoice, cues: cues)
        self.named = named

        let anonymous = order.filter { named[$0] == nil }
        numbered = Dictionary(uniqueKeysWithValues: anonymous.enumerated().map { ($1, "Speaker \($0 + 1)") })
    }

    func label(for piece: Piece) -> String {
        if let spoken = naming.name(for: piece.span, cues: cues) { return spoken }
        if let voice = piece.voice {
            return named[voice] ?? numbered[voice] ?? "Speaker"
        }
        return piece.role == .others ? "Others" : "Speaker"
    }
}
