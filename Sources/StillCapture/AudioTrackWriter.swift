#if os(macOS) || os(iOS)
@preconcurrency import AVFoundation
import Foundation

public final class AudioTrackWriter: @unchecked Sendable {
    public static let sampleRate: Double = 16_000

    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    private let lock = NSLock()
    private var closed = false
    private var firstTimestamp: UInt64?

    public var firstHostTime: UInt64? {
        lock.withLock { firstTimestamp }
    }

    public init(url: URL, input: AVAudioFormat) throws {
        guard let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output)
        else { throw CaptureError.unsupportedFormat }
        self.output = output
        self.converter = converter
        file = try AVAudioFile(
            forWriting: url,
            // Uncompressed on purpose: compressed audio is unreadable unless the file is closed, so a crash would lose the call.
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
            guard !closed, buffer.frameLength > 0 else { return }
            if firstTimestamp == nil { firstTimestamp = hostTime }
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
            if error == nil, converted.frameLength > 0 {
                try? file.write(from: converted)
            }
        }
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
}

public enum CaptureError: Error, Equatable {
    case unsupportedFormat
    case coreAudio(String, OSStatus)
    case microphoneDenied
    case alreadyRecording
}
#endif
