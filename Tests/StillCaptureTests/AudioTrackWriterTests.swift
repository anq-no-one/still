@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import StillCapture

@Suite final class AudioTrackWriterTests {
    let url = FileManager.default.temporaryDirectory.appending(path: "still-\(UUID().uuidString).caf")
    let start = mach_absolute_time()

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    private func tone(seconds: Double, rate: Double) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate)))
        buffer.frameLength = buffer.frameCapacity
        for frame in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![0][frame] = sin(Float(frame) * 0.05) * 0.5
        }
        return buffer
    }

    private func hostTime(after seconds: Double) -> UInt64 {
        AVAudioTime.hostTime(forSeconds: AVAudioTime.seconds(forHostTime: start) + seconds)
    }

    private func recordedSeconds() throws -> Double {
        let file = try AVAudioFile(forReading: url)
        return Double(file.length) / file.fileFormat.sampleRate
    }

    @Test func keepsRealDurationWhenTheDeviceRateChanges() throws {
        let writer = try AudioTrackWriter(url: url, input: try tone(seconds: 1, rate: 48_000).format, createdAt: start)

        writer.write(try tone(seconds: 1, rate: 48_000), hostTime: hostTime(after: 0))
        writer.write(try tone(seconds: 1, rate: 24_000), hostTime: hostTime(after: 1))
        writer.close()

        #expect(abs(try recordedSeconds() - 2) < 0.05)
    }

    @Test func fillsSilenceWhereAudioStoppedSoTracksStayAligned() throws {
        let writer = try AudioTrackWriter(url: url, input: try tone(seconds: 1, rate: 48_000).format, createdAt: start)

        writer.write(try tone(seconds: 1, rate: 48_000), hostTime: hostTime(after: 0))
        writer.write(try tone(seconds: 1, rate: 48_000), hostTime: hostTime(after: 5))
        writer.close()

        #expect(abs(try recordedSeconds() - 6) < 0.05)
    }

    @Test func missingHostTimeDoesNotAddSilenceBeforeTheFirstValidBuffer() throws {
        let buffer = try tone(seconds: 1, rate: AudioTrackWriter.sampleRate)
        let validHostTime = AVAudioTime.hostTime(forSeconds: 30)
        let writer = try AudioTrackWriter(url: url, input: buffer.format, createdAt: validHostTime)

        writer.write(buffer, hostTime: 0)
        writer.write(buffer, hostTime: validHostTime)

        #expect(writer.close() == validHostTime)
        #expect(try recordedSeconds() == 1)
    }

    @Test func reportsAStallOnlyAfterTheLimitWithoutAudio() throws {
        let writer = try AudioTrackWriter(url: url, input: try tone(seconds: 1, rate: 48_000).format, createdAt: start)
        writer.write(try tone(seconds: 0.1, rate: 48_000), hostTime: hostTime(after: 0))

        #expect(!writer.hasStalled(at: hostTime(after: 2), after: 3))
        #expect(writer.hasStalled(at: hostTime(after: 4), after: 3))
        writer.noteRestart(at: hostTime(after: 4))
        #expect(!writer.hasStalled(at: hostTime(after: 5), after: 3))
        #expect(writer.secondsWithoutAudio(at: hostTime(after: 5)) > 4.5)
    }
}
