#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

@MainActor
public final class MicrophoneRecorder {
    let engine = AVAudioEngine()
    private var writer: AudioTrackWriter?
    private var tapped: AVAudioNode?
    private var configurationChanges: (any NSObjectProtocol)?

    public init() {}

    public static func requestAccess() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    public func start(writingTo url: URL) throws {
        try start(writingTo: url, tapping: engine.inputNode)
    }

    func start(writingTo url: URL, tapping input: AVAudioNode) throws {
        guard writer == nil else { throw CaptureError.alreadyRecording }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.unsupportedFormat }
        let writer = try AudioTrackWriter(url: url, input: format)
        do {
            try run(input, into: writer)
        } catch {
            writer.close()
            throw error
        }
        self.writer = writer
        configurationChanges = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.engine.isRunning else { return }
                self.restart()
            }
        }
    }

    @discardableResult
    public func restartIfStalled(after limit: TimeInterval) -> Bool {
        guard let writer, writer.hasStalled(at: mach_absolute_time(), after: limit) else { return false }
        restart()
        return true
    }

    public func stop() -> UInt64? {
        guard let writer else { return nil }
        configurationChanges.map(NotificationCenter.default.removeObserver)
        configurationChanges = nil
        detach()
        tapped = nil
        let first = writer.close()
        self.writer = nil
        return first
    }

    private func restart() {
        guard let writer, let input = tapped else { return }
        writer.noteRestart()
        detach()
        try? run(input, into: writer)
    }

    private func run(_ input: AVAudioNode, into writer: AudioTrackWriter) throws {
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.unsupportedFormat }
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { @Sendable buffer, time in
            let hostTime = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            writer.write(buffer, hostTime: hostTime)
        }
        tapped = input
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
    }

    private func detach() {
        tapped?.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
    }
}
#endif
