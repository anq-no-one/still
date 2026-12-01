import Foundation

public struct Span: Sendable, Equatable {
    public let start: TimeInterval
    public let end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = max(start, end)
    }

    public var duration: TimeInterval { end - start }

    public func overlap(with other: Span) -> TimeInterval {
        max(0, min(end, other.end) - max(start, other.start))
    }
}

public struct SpeakerNaming: Sendable {
    public var captionLag: TimeInterval
    public var phraseShare: Double
    public var voiceShare: Double
    public var ownerShare: Double

    public init(captionLag: TimeInterval = 1.0, phraseShare: Double = 0.6, voiceShare: Double = 0.5, ownerShare: Double = 0.5) {
        self.captionLag = captionLag
        self.phraseShare = phraseShare
        self.voiceShare = voiceShare
        self.ownerShare = ownerShare
    }

    public func ownerName(among cues: [Cue], speaking: [Span]) -> String? {
        guard !speaking.isEmpty else { return nil }
        let totals = cueTime(byName: cues)
        let overlaps = overlapByName(cues, with: speaking)
        return overlaps
            .filter { name, overlap in overlap >= 2 && overlap / max(totals[name] ?? 0, .ulpOfOne) >= ownerShare }
            .max { $0.value < $1.value }?
            .key
    }

    public func name(for span: Span, cues: [Cue]) -> String? {
        guard span.duration > 0 else { return nil }
        return strongestName(overlapByName(cues, with: [span]), minimum: phraseShare * span.duration)
    }

    public func voiceNames(_ voices: [Int: [Span]], cues: [Cue]) -> [Int: String] {
        voices.compactMapValues { spans in
            let overlaps = overlapByName(cues, with: spans)
            return strongestName(overlaps, minimum: voiceShare * overlaps.values.reduce(0, +))
        }
    }

    private func strongestName(_ overlaps: [String: TimeInterval], minimum: TimeInterval) -> String? {
        guard let best = overlaps.max(by: { $0.value < $1.value }), best.value >= minimum,
              !overlaps.contains(where: { $0.key != best.key && abs($0.value - best.value) < 0.000_001 })
        else { return nil }
        return best.key
    }

    private func shifted(_ cue: Cue) -> Span {
        Span(start: cue.start - captionLag, end: cue.end - captionLag)
    }

    private func cueTime(byName cues: [Cue]) -> [String: TimeInterval] {
        cues.reduce(into: [:]) { totals, cue in totals[cue.name, default: 0] += shifted(cue).duration }
    }

    private func overlapByName(_ cues: [Cue], with spans: [Span]) -> [String: TimeInterval] {
        cues.reduce(into: [:]) { totals, cue in
            let span = shifted(cue)
            let overlap = spans.reduce(0) { $0 + $1.overlap(with: span) }
            if overlap > 0 { totals[cue.name, default: 0] += overlap }
        }
    }
}
