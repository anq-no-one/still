#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

@MainActor
public final class MicrophoneRecorder {
    private let engine = AVAudioEngine()
    private var writer: AudioTrackWriter?

    public init() {}

    public static func requestAccess() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    public func start(writingTo url: URL) throws {
        guard writer == nil else { throw CaptureError.alreadyRecording }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.unsupportedFormat }
        let writer = try AudioTrackWriter(url: url, input: format)
        // AVFoundation delivers buffers on its own queue, outside the main actor.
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
    }

    public func stop() -> UInt64? {
        guard let writer else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
        let first = writer.close()
        self.writer = nil
        return first
    }
}
#endif
