#if os(macOS)
@preconcurrency import AVFoundation
import CoreAudio
import Synchronization

public enum CallAudioAccess {
    public static func verify() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            do {
                return try await captureTestSignal()
            } catch {
                return false
            }
        }.value
    }

    private static func captureTestSignal() async throws -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid = getpid()
        var process = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &process
        )
        guard status == noErr, process != kAudioObjectUnknown else { return false }

        let description = CATapDescription(monoMixdownOfProcesses: [process])
        description.isPrivate = true
        description.muteBehavior = .muted
        let tap = ProcessTapRecorder()
        let receivedSignal = Atomic(false)
        try tap.start(description) { format in
            guard format.commonFormat == .pcmFormatFloat32, format.channelCount == 1 else {
                throw CaptureError.unsupportedFormat
            }
            return { _, data, _, _, _ in
                if receivedSignal.load(ordering: .relaxed) { return }
                let buffer = data.pointee.mBuffers
                guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { return }
                if containsSignal(UnsafeBufferPointer(start: samples, count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.stride)) {
                    receivedSignal.store(true, ordering: .relaxed)
                }
            }
        }
        defer { _ = tap.stop() }

        let engine = try playTestSignal()
        defer { engine.stop() }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while clock.now < deadline {
            if receivedSignal.load(ordering: .relaxed) { return true }
            try await clock.sleep(for: .milliseconds(50))
        }
        return false
    }

    private static func playTestSignal() throws -> AVAudioEngine {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
              let signal = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480),
              let samples = signal.floatChannelData?[0] else { throw CaptureError.unsupportedFormat }
        signal.frameLength = signal.frameCapacity
        for frame in 0..<Int(signal.frameLength) {
            samples[frame] = sin(Float(frame) * .pi / 24) * 0.01
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.scheduleBuffer(signal, at: nil, options: .loops, completionHandler: nil)
        player.play()
        return engine
    }

    static func containsSignal(_ samples: UnsafeBufferPointer<Float>) -> Bool {
        samples.contains { abs($0) > 0.001 }
    }
}
#endif
