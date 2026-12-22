@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import StillCapture

@Suite struct HTTPRequestTests {
    private func request(_ body: String, origin: String = CaptionBridge.extensionOrigin, length: Int? = nil) -> Data {
        Data("POST /captions HTTP/1.1\r\nHost: 127.0.0.1\r\nOrigin: \(origin)\r\nContent-Length: \(length ?? body.utf8.count)\r\n\r\n\(body)".utf8)
    }

    @Test func readsMethodPathOriginAndBody() {
        let parsed = HTTPRequest.parse(request(#"{"a":1}"#))

        #expect(parsed == .complete(HTTPRequest(method: "POST", path: "/captions", origin: CaptionBridge.extensionOrigin, body: Data(#"{"a":1}"#.utf8))))
    }

    @Test func waitsForTheWholeBody() {
        #expect(HTTPRequest.parse(request("{", length: 10)) == .incomplete)
        #expect(HTTPRequest.parse(Data("POST /captions HTTP/1.1\r\nOrigin: x".utf8)) == .incomplete)
    }
}

@Suite struct MeetCaptionLayoutTests {
    @Test func smallerSingleLinesAreNames() {
        let names = MeetCaptionLayout.nameBlocks(lines: [1, 1, 1, 2], heights: [16, 25, 15, 0])

        #expect(names == [true, false, true, false])
    }

    @Test func withoutSizesNamesAlternateFromTheNewestCaption() {
        let names = MeetCaptionLayout.nameBlocks(lines: [1, 1, 1, 1, 1], heights: [0, 0, 0, 0, 0])

        #expect(names == [false, true, false, true, false])
    }
}

@MainActor
private final class ToneInput {
    private var engine: AVAudioEngine?
    var rate: Double

    init(rate: Double) {
        self.rate = rate
    }

    func attach(to engine: AVAudioEngine) throws -> AVAudioNode {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4_096)
        self.engine = engine
        return player
    }

    func playOneSecond() async throws {
        let engine = try #require(engine)
        let player = try #require(engine.attachedNodes.compactMap { $0 as? AVAudioPlayerNode }.first)
        let format = engine.manualRenderingFormat
        let tone = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate)))
        tone.frameLength = tone.frameCapacity
        for frame in 0..<Int(tone.frameLength) {
            tone.floatChannelData![0][frame] = sin(Float(frame) * 0.05) * 0.5
        }
        player.scheduleBuffer(tone, completionHandler: nil)
        player.play()
        let slices = Int(rate) / 4_096 + 1
        await withCheckedContinuation { done in
            DispatchQueue(label: "render").async {
                let output = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4_096)!
                for _ in 0..<slices { _ = try? engine.renderOffline(4_096, to: output) }
                done.resume()
            }
        }
        try await Task.sleep(for: .milliseconds(300))
    }
}

@Suite struct MicrophoneRecorderTests {
    @Test @MainActor func recordsBuffersThatTheEngineDeliversOffTheMainThread() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "still-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = MicrophoneRecorder()
        let input = ToneInput(rate: 48_000)

        try recorder.start(writingTo: url, input: input.attach)
        defer { _ = recorder.stop() }
        try await input.playOneSecond()

        #expect(recorder.stop() != nil)
        let frames = try AVAudioFile(forReading: url).length
        #expect((8_001...17_000).contains(frames))
    }

    @Test @MainActor func keepsRecordingWhenTheHeadsetChangesItsSampleRate() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "still-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = MicrophoneRecorder()
        let input = ToneInput(rate: 24_000)
        try recorder.start(writingTo: url, input: input.attach)
        defer { _ = recorder.stop() }
        try await input.playOneSecond()
        let before = try AVAudioFile(forReading: url).length

        input.rate = 48_000
        #expect(recorder.restartIfStalled(after: 0))
        try await input.playOneSecond()

        _ = recorder.stop()
        #expect(before > 8_000)
        #expect(try AVAudioFile(forReading: url).length > before + 8_000)
    }
}
