import Foundation

public enum TranscriptionExit {
    public static let retry: Int32 = 75
}

public struct TranscriptionQueue: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case transcribe(Meeting)
        case wait(String)
        case none
    }

    public private(set) var current: Meeting?
    public private(set) var rushed = false
    private var meetings: [Meeting] = []
    private var failedIDs: Set<String> = []
    private var retryAt: [String: Date] = [:]

    public init() {}

    public var waiting: [Meeting] {
        meetings.filter { $0.id != current?.id && !failedIDs.contains($0.id) }
    }

    public var failed: [Meeting] {
        meetings.filter { failedIDs.contains($0.id) }
    }

    public var canRush: Bool {
        !rushed && !(waiting.isEmpty && failed.isEmpty)
    }

    public mutating func update(untranscribed: [Meeting]) {
        meetings = untranscribed.sorted { $0.startedAt < $1.startedAt }
        let ids = Set(meetings.map(\.id))
        failedIDs.formIntersection(ids)
        retryAt = retryAt.filter { ids.contains($0.key) }
        settle()
    }

    public mutating func rush() {
        failedIDs.removeAll()
        retryAt.removeAll()
        rushed = true
        settle()
    }

    public func next(on state: MachineState, policy: IdlePolicy, at now: Date = Date()) -> Step {
        guard current == nil, !waiting.isEmpty else { return .none }
        guard let meeting = waiting.first(where: { retryAt[$0.id].map { $0 <= now } ?? true }) else {
            return .wait("recording files are not ready")
        }
        if rushed && !state.inCall { return .transcribe(meeting) }
        switch policy.verdict(for: state) {
        case .run: return .transcribe(meeting)
        case .wait(let reason): return .wait(reason)
        }
    }

    public mutating func begin(_ meeting: Meeting) {
        current = meeting
    }

    public mutating func deferCurrent(until date: Date) {
        guard let current else { return }
        retryAt[current.id] = date
        self.current = nil
    }

    public mutating func finish(_ meeting: Meeting, succeeded: Bool) {
        retryAt[meeting.id] = nil
        if succeeded {
            meetings.removeAll { $0.id == meeting.id }
        } else {
            failedIDs.insert(meeting.id)
        }
        current = nil
        settle()
    }

    private mutating func settle() {
        if current == nil && waiting.isEmpty { rushed = false }
    }
}
