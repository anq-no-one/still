import Foundation

public struct ReadableTurns: Sendable {
    public var pause: TimeInterval
    public var interruptedPause: TimeInterval
    public var interjectionWords: Int
    public var longestTurn: TimeInterval

    public init(pause: TimeInterval = 6, interruptedPause: TimeInterval = 3, interjectionWords: Int = 2, longestTurn: TimeInterval = 90) {
        self.pause = pause
        self.interruptedPause = interruptedPause
        self.interjectionWords = interjectionWords
        self.longestTurn = longestTurn
    }

    func joined(_ phrases: [Phrase], unidentified: Set<String>) -> [Phrase] {
        phrases.reduce(into: []) { turns, phrase in
            guard !unidentified.contains(phrase.speaker), let index = turn(continuedBy: phrase, in: turns) else {
                turns.append(phrase)
                return
            }
            let turn = turns[index]
            turns[index] = Phrase(speaker: turn.speaker, start: turn.start, end: max(turn.end, phrase.end), text: "\(turn.text) \(phrase.text)")
        }
    }

    private func turn(continuedBy phrase: Phrase, in turns: [Phrase]) -> Int? {
        guard let index = turns.lastIndex(where: { $0.speaker == phrase.speaker || !isInterjection($0) }),
              turns[index].speaker == phrase.speaker else { return nil }
        let interrupted = index != turns.index(before: turns.endIndex)
        guard phrase.start - turns[index].end <= (interrupted ? interruptedPause : pause),
              phrase.end - turns[index].start <= longestTurn else { return nil }
        return index
    }

    private func isInterjection(_ phrase: Phrase) -> Bool {
        phrase.text.split(separator: " ").count <= interjectionWords
    }
}
