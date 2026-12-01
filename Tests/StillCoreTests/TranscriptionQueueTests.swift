import Foundation
import Testing
@testable import StillCore

@Suite struct TranscriptionQueueTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let policy = IdlePolicy()

    private func meeting(_ id: String, hoursAgo: Double) -> Meeting {
        Meeting(id: id, title: id, app: "Zoom", startedAt: start.addingTimeInterval(-hoursAgo * 3600), endedAt: start, recordedOn: "mac",
                tracks: [Track(role: .me, file: "me.caf", startOffset: 0)])
    }

    private func state(load: Double = 0.1, inCall: Bool = false) -> MachineState {
        MachineState(power: .adapter, thermal: .nominal, lowPowerMode: false, cpuLoad: load, availableMemory: 8 << 30, inCall: inCall)
    }

    private func queue(_ meetings: Meeting...) -> TranscriptionQueue {
        var queue = TranscriptionQueue()
        queue.update(untranscribed: meetings)
        return queue
    }

    @Test func transcribesTheOldestMeetingFirstOnAnIdleMac() {
        let queue = queue(meeting("new", hoursAgo: 1), meeting("old", hoursAgo: 2))

        #expect(queue.waiting.map(\.id) == ["old", "new"])
        #expect(queue.next(on: state(), policy: policy) == .transcribe(meeting("old", hoursAgo: 2)))
    }

    @Test func waitsWithTheReasonWhileTheMacIsBusy() {
        let queue = queue(meeting("a", hoursAgo: 1))

        #expect(queue.next(on: state(load: 9), policy: policy) == .wait("the CPU is busy"))
    }

    @Test func transcribeNowIgnoresABusyMacButNotACall() {
        var queue = queue(meeting("a", hoursAgo: 1))
        queue.rush()

        #expect(queue.next(on: state(load: 9), policy: policy) == .transcribe(meeting("a", hoursAgo: 1)))
        #expect(queue.next(on: state(inCall: true), policy: policy) == .wait("a call is in progress"))
    }

    @Test func runsOneMeetingAtATime() {
        var queue = queue(meeting("a", hoursAgo: 2), meeting("b", hoursAgo: 1))
        queue.begin(meeting("a", hoursAgo: 2))

        #expect(queue.waiting.map(\.id) == ["b"])
        #expect(queue.next(on: state(), policy: policy) == .none)
    }

    @Test func failedMeetingsLeaveTheQueueUntilTranscribeNow() {
        var queue = queue(meeting("a", hoursAgo: 1))
        queue.begin(meeting("a", hoursAgo: 1))
        queue.finish(meeting("a", hoursAgo: 1), succeeded: false)
        queue.update(untranscribed: [meeting("a", hoursAgo: 1)])

        #expect(queue.failed.map(\.id) == ["a"])
        #expect(queue.next(on: state(), policy: policy) == .none)
        #expect(queue.canRush)

        queue.rush()

        #expect(queue.failed.isEmpty)
        #expect(queue.next(on: state(), policy: policy) == .transcribe(meeting("a", hoursAgo: 1)))
    }

    @Test func transcribeNowEndsWhenTheQueueIsEmpty() {
        var queue = queue(meeting("a", hoursAgo: 1))
        queue.rush()
        #expect(!queue.canRush)

        queue.begin(meeting("a", hoursAgo: 1))
        queue.finish(meeting("a", hoursAgo: 1), succeeded: true)

        #expect(!queue.rushed)
        #expect(queue.waiting.isEmpty)
        #expect(!queue.canRush)
    }
    @Test func unavailableAudioWaitsWithoutBlockingTheNextMeeting() {
        let first = meeting("a", hoursAgo: 2)
        let second = meeting("b", hoursAgo: 1)
        var queue = queue(first, second)
        queue.begin(first)
        let retry = start.addingTimeInterval(300)
        queue.deferCurrent(until: retry)

        #expect(queue.next(on: state(), policy: policy, at: start) == .transcribe(second))
        queue.begin(second)
        queue.finish(second, succeeded: true)
        #expect(queue.next(on: state(), policy: policy, at: start) == .wait("recording files are not ready"))
        #expect(queue.next(on: state(), policy: policy, at: retry) == .transcribe(first))
    }

}
