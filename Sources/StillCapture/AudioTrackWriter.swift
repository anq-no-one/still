#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

public final class AudioTrackWriter: @unchecked Sendable {
    public static let sampleRate: Double = 16_000
    static let largestJitter: TimeInterval = 0.25

    private let file: AVAudioFile
    private let output: AVAudioFormat
    private let lock = NSLock()
    private var converter: AVAudioConverter
    private var closed = false
    private var firstTimestamp: UInt64?
    private var nextSeconds: TimeInterval?
    private var lastAudio: TimeInterval
    private var lastRestart: TimeInterval

    public var firstHostTime: UInt64? {
        lock.withLock { firstTimestamp }
    }

    public init(url: URL, input: AVAudioFormat, createdAt hostTime: UInt64 = mach_absolute_time()) throws {
        guard let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output)
        else { throw CaptureError.unsupportedFormat }
        self.output = output
        self.converter = converter
        let createdAt = AVAudioTime.seconds(forHostTime: hostTime)
        lastAudio = createdAt
        lastRestart = createdAt
        file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: Self.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ],
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
    }

    public func write(_ buffer: AVAudioPCMBuffer, hostTime: UInt64) {
        lock.withLock {
            guard !closed, hostTime != 0, buffer.frameLength > 0, useConverter(for: buffer.format) else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * output.sampleRate / buffer.format.sampleRate) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if supplied {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, converted.frameLength > 0 else { return }
            let seconds = AVAudioTime.seconds(forHostTime: hostTime)
            guard fillGap(before: seconds), (try? file.write(from: converted)) != nil else { return }
            if firstTimestamp == nil { firstTimestamp = hostTime }
            nextSeconds = (nextSeconds.map { max($0, seconds) } ?? seconds) + Double(buffer.frameLength) / buffer.format.sampleRate
            lastAudio = seconds
        }
    }

    public func secondsWithoutAudio(at hostTime: UInt64) -> TimeInterval {
        lock.withLock { AVAudioTime.seconds(forHostTime: hostTime) - lastAudio }
    }

    public func hasStalled(at hostTime: UInt64, after limit: TimeInterval) -> Bool {
        lock.withLock { AVAudioTime.seconds(forHostTime: hostTime) - max(lastAudio, lastRestart) > limit }
    }

    public func noteRestart(at hostTime: UInt64 = mach_absolute_time()) {
        lock.withLock { lastRestart = AVAudioTime.seconds(forHostTime: hostTime) }
    }

    @discardableResult
    public func close() -> UInt64? {
        lock.withLock {
            if !closed {
                closed = true
                file.close()
            }
            return firstTimestamp
        }
    }

    private func useConverter(for input: AVAudioFormat) -> Bool {
        if converter.inputFormat == input { return true }
        guard let replacement = AVAudioConverter(from: input, to: output) else { return false }
        converter = replacement
        return true
    }

    private func fillGap(before seconds: TimeInterval) -> Bool {
        guard let expected = nextSeconds, seconds - expected > Self.largestJitter else { return true }
        let frames = AVAudioFrameCount((seconds - expected) * output.sampleRate)
        guard let silence = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: frames) else { return false }
        silence.frameLength = frames
        return (try? file.write(from: silence)) != nil
    }
}

public enum CaptureError: Error, Equatable {
    case unsupportedFormat
    case coreAudio(String, OSStatus)
    case microphoneDenied
    case alreadyRecording
}
#endif
