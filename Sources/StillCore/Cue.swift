import Foundation

public struct Cue: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        case teamsCaptions
        case meetCaptions
        case activeSpeaker
    }

    public let name: String
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String?
    public let source: Source

    public init(name: String, start: TimeInterval, end: TimeInterval, text: String? = nil, source: Source) {
        self.name = name
        self.start = start
        self.end = max(start, end)
        self.text = text
        self.source = source
    }
}
