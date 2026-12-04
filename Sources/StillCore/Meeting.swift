import Foundation

public struct Meeting: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public var title: String
    public var app: String
    public var startedAt: Date
    public var endedAt: Date?
    public var recordedOn: String
    public var tracks: [Track]
    public var ownerName: String?
    public let recordedWith: String?
    private var lostAudio: Bool?

    public init(
        id: String,
        title: String,
        app: String,
        startedAt: Date,
        endedAt: Date? = nil,
        recordedOn: String,
        tracks: [Track] = [],
        ownerName: String? = nil,
        recordedWith: String? = nil
    ) {
        self.id = id
        self.title = title
        self.app = app
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.recordedOn = recordedOn
        self.tracks = tracks
        self.ownerName = ownerName
        self.recordedWith = recordedWith
    }

    public var audioLost: Bool {
        lostAudio ?? false
    }

    public mutating func close(at end: Date, audioReadable: Bool) {
        endedAt = max(end, startedAt)
        lostAudio = audioReadable ? nil : true
    }

    public var duration: TimeInterval? {
        endedAt.map { $0.timeIntervalSince(startedAt) }
    }

    public static func makeID(startedAt: Date, app: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let slug = app.lowercased().filter { $0.isLetter || $0.isNumber }
        let suffix = UUID().uuidString.prefix(4).lowercased()
        return "\(formatter.string(from: startedAt))-\(slug.isEmpty ? "call" : slug)-\(suffix)"
    }
}

public struct Track: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable {
        case me
        case others
        case room
    }

    public let role: Role
    public let file: String
    public var startOffset: TimeInterval

    public init(role: Role, file: String, startOffset: TimeInterval) {
        self.role = role
        self.file = file
        self.startOffset = startOffset
    }
}
