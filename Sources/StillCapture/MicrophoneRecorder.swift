#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

@MainActor
public final class MicrophoneRecorder {
    let engine = AVAudioEngine()
    private var writer: AudioTrackWriter?
    private var tapped: AVAudioNode?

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
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { @Sendable buffer, time in
            writer.write(buffer, hostTime: time.hostTime)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            writer.close()
            throw error
        }
        self.writer = writer
        tapped = input
    }

    public func stop() -> UInt64? {
        guard let writer else { return nil }
        tapped?.removeTap(onBus: 0)
        tapped = nil
        engine.stop()
        engine.reset()
        let first = writer.close()
        self.writer = nil
        return first
    }
}
#endif
