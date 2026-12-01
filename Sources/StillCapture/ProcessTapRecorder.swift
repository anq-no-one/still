#if os(macOS)
@preconcurrency import AVFoundation
import CoreAudio
import Foundation

public final class ProcessTapRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "still.process-tap", qos: .userInitiated)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var writer: AudioTrackWriter?

    public init() {}

    public func start(bundleIDs: [String], writingTo url: URL) throws {
        let description = CATapDescription(monoMixdownOfProcesses: [])
        description.bundleIDs = bundleIDs
        description.isProcessRestoreEnabled = true
        description.isPrivate = true
        description.muteBehavior = .unmuted
        description.name = "Still"

        try start(description) { input in
            let writer = try AudioTrackWriter(url: url, input: input)
            self.writer = writer
            return { _, data, time, _, _ in
                guard let buffer = AVAudioPCMBuffer(pcmFormat: input, bufferListNoCopy: data, deallocator: nil) else { return }
                writer.write(buffer, hostTime: time.pointee.mHostTime)
            }
        }
    }

    func start(_ description: CATapDescription, makeIOProc: (AVAudioFormat) throws -> AudioDeviceIOBlock) throws {
        do {
            try check("create tap") { AudioHardwareCreateProcessTap(description, &tapID) }
            try makeDevice(tapUID: description.uuid.uuidString)
            var format = try tapFormat()
            guard let input = AVAudioFormat(streamDescription: &format) else { throw CaptureError.unsupportedFormat }
            let ioProc = try makeIOProc(input)
            try check("create io proc") {
                AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue, ioProc)
            }
            try check("start device") { AudioDeviceStart(deviceID, procID) }
        } catch {
            _ = stop()
            throw error
        }
    }

    public func stop() -> UInt64? {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        let first = writer?.close()
        writer = nil
        return first
    }

    private func makeDevice(tapUID: String) throws {
        let output = try defaultOutputUID()
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Still",
            kAudioAggregateDeviceUIDKey: "com.andrii.still.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID]],
        ]
        try check("create aggregate device") { AudioHardwareCreateAggregateDevice(settings as CFDictionary, &deviceID) }
    }

    private func tapFormat() throws -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check("read tap format") { AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format) }
        return format
    }

    private func defaultOutputUID() throws -> String {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        try check("read output device") { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) }

        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try check("read output uid") { AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) }
        guard let value = uid?.takeRetainedValue() else { throw CaptureError.coreAudio("read output uid", -1) }
        return value as String
    }

    private func check(_ step: String, _ call: () -> OSStatus) throws {
        let status = call()
        guard status == noErr else { throw CaptureError.coreAudio(step, status) }
    }
}
#endif
