import Foundation
import Observation
import StillCapture
import StillCore

@MainActor
@Observable
final class TranscriptionScheduler {
    private(set) var queue = TranscriptionQueue()
    private(set) var waitReason: String?
    private(set) var startedAt: Date?
    private let library: Library
    private let policy = IdlePolicy()
    private let isRecording: () -> Bool
    private var loop: Task<Void, Never>?

    init(library: Library, isRecording: @escaping () -> Bool) {
        self.library = library
        self.isRecording = isRecording
    }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.runNext()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    func poke() {
        Task { await runNext() }
    }

    func transcribeNow() {
        queue.rush()
        waitReason = nil
        poke()
    }

    private func runNext() async {
        guard queue.current == nil else { return }
        let device = LibraryAccess.deviceName
        queue.update(untranscribed: library.untranscribed(by: device, at: Date()))
        let meeting: Meeting
        switch queue.next(on: MachineMonitor.state(inCall: isRecording()), policy: policy) {
        case .none:
            waitReason = nil
            return
        case .wait(let reason):
            waitReason = reason
            return
        case .transcribe(let next):
            waitReason = nil
            meeting = next
        }

        queue.begin(meeting)
        startedAt = Date()
        let exit = await transcribe(meeting, device: device)
        startedAt = nil
        if exit != 0 {
            Diagnostics.record(.transcriptionFailed, errorCode: Int(exit))
        }
        queue.finish(meeting, succeeded: exit == 0)
        await runNext()
    }

    private func transcribe(_ meeting: Meeting, device: String) async -> Int32 {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/still-transcribe")
        process.arguments = [meeting.id, "--device", device]
        process.environment = ["STILL_LIBRARY": library.root.path]
        process.qualityOfService = .utility
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }
}
