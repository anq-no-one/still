import Testing
@testable import StillCapture

struct CallAudioAccessTests {
    @Test func rejectsSilentTapBuffers() {
        let silence: [Float] = [0, 0, 0.00001, -0.00001]
        #expect(!silence.withUnsafeBufferPointer(CallAudioAccess.containsSignal))
    }

    @Test func recognizesTestSignalInTapBuffers() {
        let samples: [Float] = [0, 0, -0.01, 0]
        #expect(samples.withUnsafeBufferPointer(CallAudioAccess.containsSignal))
    }
}
