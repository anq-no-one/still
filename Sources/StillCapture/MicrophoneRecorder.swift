#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

@MainActor
public final class MicrophoneRecorder {
    private var engine: AVAudioEngine?
    private var makeInput: (AVAudioEngine) throws -> AVAudioNode = { $0.inputNode }
    private var writer: AudioTrackWriter?
    private var tapped: AVAudioNode?
    private var configurationChanges: (any NSObjectProtocol)?

    public init() {}

    public static func requestAccess() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    public func start(writingTo url: URL) throws {
        try start(writingTo: url) { $0.inputNode }
    }

    func start(writingTo url: URL, input makeInput: @escaping (AVAudioEngine) throws -> AVAudioNode) throws {
        guard writer == nil else { throw CaptureError.alreadyRecording }
        self.makeInput = makeInput
        do {
            try capture { try AudioTrackWriter(url: url, input: $0) }
        } catch {
            _ = stop()
            throw error
        }
    }

    @discardableResult
    public func restartIfStalled(after limit: TimeInterval) -> Bool {
        guard let writer, writer.hasStalled(at: mach_absolute_time(), after: limit) else { return false }
        restart()
        return true
    }

    public func stop() -> UInt64? {
        detach()
        let first = writer?.close()
        writer = nil
        return first
    }

    private func restart() {
        guard let writer else { return }
        writer.noteRestart()
        detach()
        try? capture { _ in writer }
    }

    private func capture(into makeWriter: (AVAudioFormat) throws -> AudioTrackWriter) throws {
        #if os(iOS)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let engine = AVAudioEngine()
        let input = try makeInput(engine)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.unsupportedFormat }
        let writer = try makeWriter(format)
        self.writer = writer
        try Self.installTap(on: input, format: format) { @Sendable buffer, time in
            let hostTime = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            writer.write(buffer, hostTime: hostTime)
        }
        self.engine = engine
        tapped = input
        configurationChanges = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.engine?.isRunning == false else { return }
                self.restart()
            }
        }
        engine.prepare()
        try engine.start()
    }

    private static func installTap(on input: AVAudioNode, format: AVAudioFormat, block: @escaping AVAudioNodeTapBlock) throws {
        #if compiler(>=6.4)
        if #available(macOS 27, iOS 27, *) {
            try input.__installTap(onBus: 0, bufferSize: 4_096, format: format, error: (), block: block)
            return
        }
        #endif
        input.installTap(onBus: 0, bufferSize: 4_096, format: format, block: block)
    }

    private func detach() {
        configurationChanges.map(NotificationCenter.default.removeObserver)
        configurationChanges = nil
        tapped?.removeTap(onBus: 0)
        tapped = nil
        engine?.stop()
        engine = nil
    }
}
#endif
