import AVFoundation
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
    private var process: Process?
    private var interruptedForRecording = false
    private var scanning = false
    private var lastRecovery: Date?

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

    func recordingWillStart() {
        guard let process, process.isRunning else { return }
        interruptedForRecording = true
        process.terminate()
    }

    private func runNext() async {
        while await runOne() {}
    }

    private func runOne() async -> Bool {
        guard queue.current == nil, !scanning else { return false }
        let now = Date()
        let shouldRecover = !isRecording() && (lastRecovery.map { now.timeIntervalSince($0) >= 60 } ?? true)
        if shouldRecover { lastRecovery = now }

        scanning = true
        let pending = await Task.detached(priority: .utility) { [library] in
            if shouldRecover {
                library.recoverInterrupted(at: now) { url in
                    guard let audio = try? AVAudioFile(forReading: url) else { return false }
                    return audio.length > 0
                }
            }
            return library.untranscribed(at: now)
        }.value
        scanning = false
        queue.update(untranscribed: pending)
        let meeting: Meeting
        switch queue.next(on: MachineMonitor.state(inCall: isRecording()), policy: policy) {
        case .none:
            waitReason = nil
            return false
        case .wait(let reason):
            waitReason = reason
            return false
        case .transcribe(let next):
            waitReason = nil
            meeting = next
        }

        queue.begin(meeting)
        startedAt = Date()
        let token = UUID()
        let exit = await transcribe(meeting, token: token)
        process = nil
        let interrupted = interruptedForRecording
        interruptedForRecording = false
        await Task.detached(priority: .utility) { [library] in
            library.releaseTranscriptionClaim(of: meeting.id, token: token)
        }.value
        startedAt = nil
        if interrupted {
            queue.deferCurrent(until: Date())
        } else if exit == TranscriptionExit.retry {
            queue.deferCurrent(until: Date().addingTimeInterval(300))
        } else {
            if exit != 0 { Diagnostics.record(.transcriptionFailed, errorCode: Int(exit)) }
            queue.finish(meeting, succeeded: exit == 0)
        }
        return !Task.isCancelled
    }

    private func transcribe(_ meeting: Meeting, token: UUID) async -> Int32 {
        let process = Process()
        self.process = process
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/still-transcribe")
        process.arguments = [meeting.id, "--claim", token.uuidString, "--app-version", LibraryAccess.appVersion]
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
