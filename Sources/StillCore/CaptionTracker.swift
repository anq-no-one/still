import Foundation

public struct CaptionRow: Equatable, Sendable, Codable {
    public let id: String
    public let speaker: String
    public let text: String

    public init(id: String, speaker: String, text: String) {
        self.id = id
        self.speaker = speaker
        self.text = text
    }
}

public struct CaptionTracker: Sendable {
    private struct Open {
        var speaker: String
        var text: String
        let first: TimeInterval
        var lastChange: TimeInterval
        var lastSeen: TimeInterval
    }

    public let source: Cue.Source
    public let settleAfter: TimeInterval
    private var open: [String: Open] = [:]
    private var order: [String] = []
    private var settled: Set<String> = []

    public init(source: Cue.Source, settleAfter: TimeInterval = 6) {
        self.source = source
        self.settleAfter = settleAfter
    }

    public mutating func observe(_ rows: [CaptionRow], at now: TimeInterval) -> [Cue] {
        let visible = rows.filter { !$0.speaker.isEmpty && !$0.text.isEmpty && !settled.contains($0.id) }
        for row in visible {
            if var entry = open[row.id] {
                if entry.text != row.text || entry.speaker != row.speaker {
                    entry.text = row.text
                    entry.speaker = row.speaker
                    entry.lastChange = now
                }
                entry.lastSeen = now
                open[row.id] = entry
            } else {
                open[row.id] = Open(speaker: row.speaker, text: row.text, first: now, lastChange: now, lastSeen: now)
                order.append(row.id)
            }
        }

        let shown = Set(visible.map(\.id))
        let settleAfter = settleAfter
        return close { id, entry in !shown.contains(id) || now - entry.lastChange >= settleAfter }
    }

    public mutating func finish() -> [Cue] {
        close { _, _ in true }
    }

    private mutating func close(where shouldClose: (String, Open) -> Bool) -> [Cue] {
        let closing = order.filter { id in open[id].map { shouldClose(id, $0) } ?? false }
        let cues = closing.compactMap { id in
            open[id].map { Cue(name: $0.speaker, start: $0.first, end: max($0.lastChange, min($0.lastSeen, $0.first + 1)), text: $0.text, source: source) }
        }
        for id in closing {
            open[id] = nil
            settled.insert(id)
        }
        order.removeAll(where: settled.contains)
        return cues
    }
}
