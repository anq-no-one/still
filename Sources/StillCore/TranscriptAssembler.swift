import Foundation

public struct TranscriptAssembler: Sendable {
    public var phraseGap: TimeInterval
    public var sentenceGap: TimeInterval
    public var longestPhrase: TimeInterval
    public var echoWindow: TimeInterval
    public var echoShare: Double
    public var naming: SpeakerNaming
    public var readableTurns: ReadableTurns

    public init(
        phraseGap: TimeInterval = 0.9,
        sentenceGap: TimeInterval = 0.3,
        longestPhrase: TimeInterval = 30,
        echoWindow: TimeInterval = 0.35,
        echoShare: Double = 0.6,
        naming: SpeakerNaming = SpeakerNaming(),
        readableTurns: ReadableTurns = ReadableTurns()
    ) {
        self.phraseGap = phraseGap
        self.sentenceGap = sentenceGap
        self.longestPhrase = longestPhrase
        self.echoWindow = echoWindow
        self.echoShare = echoShare
        self.naming = naming
        self.readableTurns = readableTurns
    }

    public func transcript(of tracks: [TrackRecognition], cues: [Cue], ownerName: String? = nil) -> Transcript {
        let remoteWords = tracks.filter { $0.role == .others }.flatMap(\.words).sorted { $0.start < $1.start }
        let microphone = tracks.filter { $0.role == .me }.flatMap { split($0, cues: []) }.filter { !isEcho($0, of: remoteWords) }
        let detectedOwner = naming.ownerName(among: cues, speaking: microphone.map(\.span))
        let remoteCues = cues.filter { $0.name != detectedOwner }
        let pieces = microphone + tracks.filter { $0.role != .me }.flatMap { split($0, cues: remoteCues) }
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
        return Transcript(phrases: readableTurns.joined(phrases, unidentified: VoiceLabels.unidentified))
    }

    private func split(_ track: TrackRecognition, cues: [Cue]) -> [Piece] {
        let orderedCues = cues.sorted { $0.start < $1.start }
        var cueIndex = orderedCues.startIndex
        var activeCues: [Cue] = []
        var pieces: [Piece] = []
        var current: [Word] = []
        var currentVoice: Int?
        var currentName: String?

        func close() {
            if !current.isEmpty {
                pieces.append(Piece(role: track.role, voice: currentVoice, captionName: currentName, words: current))
            }
            current = []
            currentVoice = nil
            currentName = nil
        }

        for word in track.words.sorted(by: { $0.start < $1.start }) {
            let voice = Self.voice(of: word, in: track.turns)
            while cueIndex < orderedCues.endIndex, orderedCues[cueIndex].start - naming.captionLag < word.end {
                activeCues.append(orderedCues[cueIndex])
                cueIndex += 1
            }
            activeCues.removeAll { $0.end - naming.captionLag <= word.start }
            let name = naming.name(for: Span(start: word.start, end: word.end), cues: activeCues)
            if let last = current.last, let first = current.first {
                let gap = word.start - last.end
                let endsSentence = last.text.last.map { ".?!…".contains($0) } ?? false
                if gap > phraseGap
                    || (voice != nil && currentVoice != nil && voice != currentVoice)
                    || (name != nil && currentName != nil && name != currentName)
                    || (endsSentence && gap > sentenceGap)
                    || word.end - first.start > longestPhrase {
                    close()
                }
            }
            if currentVoice == nil { currentVoice = voice }
            if currentName == nil { currentName = name }
            current.append(word)
        }
        close()
        return pieces
    }

    private func isEcho(_ piece: Piece, of remote: [Word]) -> Bool {
        let spoken = piece.words.map { (word: $0, text: Self.normalized($0.text)) }.filter { !$0.text.isEmpty }
        guard spoken.count >= 3 else { return false }
        let first = remote.partitioningIndex { $0.start >= piece.span.start - echoWindow }
        let nearby = remote[first...].prefix { $0.start <= piece.span.end + echoWindow }
        var index = nearby.startIndex
        var repeated = 0
        for (word, text) in spoken {
            while index < nearby.endIndex, nearby[index].start < word.start - echoWindow { index += 1 }
            if let match = nearby[index...].prefix(while: { $0.start <= word.start + echoWindow })
                .firstIndex(where: { Self.normalized($0.text) == text }) {
                repeated += 1
                index = match + 1
            }
        }
        return repeated >= 3 && Double(repeated) / Double(spoken.count) >= echoShare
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
    let captionName: String?
    let words: [Word]

    var span: Span {
        Span(start: words.first?.start ?? 0, end: words.last?.end ?? 0)
    }
}

private struct VoiceLabels {
    static let others = "Others"
    static let unknown = "Speaker"
    static let unidentified: Set<String> = [others, unknown]

    private let cues: [Cue]
    private let naming: SpeakerNaming
    private let named: [Int: String]
    private let numbered: [Int: String]
    private let onlyRemoteVoice: Int?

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
        onlyRemoteVoice = order.count == 1 && Set(cues.map(\.name)).count <= 1 ? order.first : nil

        let anonymous = order.filter { named[$0] == nil }
        numbered = Dictionary(uniqueKeysWithValues: anonymous.enumerated().map { ($1, "Speaker \($0 + 1)") })
    }

    func label(for piece: Piece) -> String {
        if let spoken = piece.captionName ?? naming.name(for: piece.span, cues: cues) { return spoken }
        if let voice = piece.voice ?? (piece.role == .others ? onlyRemoteVoice : nil) {
            return named[voice] ?? numbered[voice] ?? Self.unknown
        }
        return piece.role == .others ? Self.others : Self.unknown
    }
}


private extension Array where Element == Word {
    func partitioningIndex(where matches: (Word) -> Bool) -> Index {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = low + (high - low) / 2
            if matches(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
