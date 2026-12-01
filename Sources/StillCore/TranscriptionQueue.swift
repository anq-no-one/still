import Foundation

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
        failedIDs.formIntersection(meetings.map(\.id))
        settle()
    }

    public mutating func rush() {
        failedIDs.removeAll()
        rushed = true
        settle()
    }

    public func next(on state: MachineState, policy: IdlePolicy) -> Step {
        guard current == nil, let meeting = waiting.first else { return .none }
        if rushed && !state.inCall { return .transcribe(meeting) }
        switch policy.verdict(for: state) {
        case .run: return .transcribe(meeting)
        case .wait(let reason): return .wait(reason)
        }
    }

    public mutating func begin(_ meeting: Meeting) {
        current = meeting
    }

    public mutating func finish(_ meeting: Meeting, succeeded: Bool) {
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
