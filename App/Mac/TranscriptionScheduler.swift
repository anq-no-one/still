import Foundation
import Observation
import StillCapture
import StillCore

@MainActor
@Observable
final class TranscriptionScheduler {
    private(set) var status = "Waiting"
    private let library: Library
    private let policy = IdlePolicy()
    private let isRecording: () -> Bool
    private var loop: Task<Void, Never>?
    private var running: Process?
    private var failed: Set<String> = []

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

    private func runNext() async {
        guard running == nil else { return }
        let device = LibraryAccess.deviceName
        let pending = library.untranscribed(by: device, at: Date()).filter { !failed.contains($0.id) }
        guard let meeting = pending.last else {
            status = "All meetings are transcribed"
            return
        }
        switch policy.verdict(for: MachineMonitor.state(inCall: isRecording())) {
        case .wait(let reason):
            status = "\(pending.count) waiting: \(reason)"
            return
        case .run:
            status = "Transcribing \(meeting.title)"
        }

        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/still-transcribe")
        process.arguments = [meeting.id, "--device", device]
        process.environment = ["STILL_LIBRARY": library.root.path]
        process.qualityOfService = .utility
        running = process
        let exit = await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
        running = nil
        guard exit == 0 else {
            Diagnostics.record(.transcriptionFailed, errorCode: Int(exit))
            failed.insert(meeting.id)
            status = "Transcription failed for \(meeting.title)"
            return
        }
        status = "Transcribed \(meeting.title)"
        await runNext()
    }
}
