#if os(macOS)
@preconcurrency import AVFoundation
import CoreAudio
import Foundation
import os

public final class ProcessTapRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "still.process-tap", qos: .userInitiated)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var writer: AudioTrackWriter?
    private var bundleIDs: [String] = []
    private let format = OSAllocatedUnfairLock<AVAudioFormat?>(uncheckedState: nil)
    private var rateListener: AudioObjectPropertyListenerBlock?

    public init() {}

    public func start(bundleIDs: [String], writingTo url: URL) throws {
        self.bundleIDs = bundleIDs
        do {
            try startTap { input in
                let writer = try AudioTrackWriter(url: url, input: input)
                self.writer = writer
                return writer
            }
        } catch {
            _ = stop()
            throw error
        }
    }

    public func restartIfStalled(after limit: TimeInterval) throws -> Bool {
        guard let writer, writer.hasStalled(at: mach_absolute_time(), after: limit) else { return false }
        writer.noteRestart()
        stopTap()
        try startTap { _ in writer }
        return true
    }

    public func secondsWithoutAudio(at hostTime: UInt64 = mach_absolute_time()) -> TimeInterval {
        writer?.secondsWithoutAudio(at: hostTime) ?? 0
    }

    private func startTap(writer makeWriter: (AVAudioFormat) throws -> AudioTrackWriter) throws {
        let description = CATapDescription(monoMixdownOfProcesses: [])
        description.bundleIDs = bundleIDs
        description.isProcessRestoreEnabled = true
        description.isPrivate = true
        description.muteBehavior = .unmuted
        description.name = "Still"

        try start(description) { input in
            let writer = try makeWriter(input)
            try followSampleRate()
            return { [format] _, data, time, _, _ in
                guard let current = format.withLockUnchecked({ $0 }),
                      let buffer = AVAudioPCMBuffer(pcmFormat: current, bufferListNoCopy: data, deallocator: nil) else { return }
                let timestamp = time.pointee
                let hostTime = timestamp.mFlags.contains(.hostTimeValid) ? timestamp.mHostTime : mach_absolute_time()
                writer.write(buffer, hostTime: hostTime)
            }
        }
    }

    func start(_ description: CATapDescription, makeIOProc: (AVAudioFormat) throws -> AudioDeviceIOBlock) throws {
        do {
            try check("create tap") { AudioHardwareCreateProcessTap(description, &tapID) }
            try makeDevice(tapUID: description.uuid.uuidString)
            let input = try streamFormat()
            format.withLockUnchecked { $0 = input }
            let ioProc = try makeIOProc(input)
            try check("create io proc") {
                AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue, ioProc)
            }
            try check("start device") { AudioDeviceStart(deviceID, procID) }
        } catch {
            stopTap()
            throw error
        }
    }

    public func stop() -> UInt64? {
        stopTap()
        let first = writer?.close()
        writer = nil
        return first
    }

    private func stopTap() {
        if let rateListener {
            var address = Self.nominalRate
            AudioObjectRemovePropertyListenerBlock(deviceID, &address, queue, rateListener)
            self.rateListener = nil
        }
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
    }

    private static var nominalRate: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func followSampleRate() throws {
        var address = Self.nominalRate
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, let input = try? self.streamFormat() else { return }
            self.format.withLockUnchecked { $0 = input }
        }
        try check("watch sample rate") { AudioObjectAddPropertyListenerBlock(deviceID, &address, queue, listener) }
        rateListener = listener
    }

    private func streamFormat() throws -> AVAudioFormat {
        var stream = try tapFormat()
        var address = Self.nominalRate
        var rate = Float64(0)
        var size = UInt32(MemoryLayout<Float64>.size)
        if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate) == noErr, rate > 0 {
            stream.mSampleRate = rate
        }
        guard let input = AVAudioFormat(streamDescription: &stream) else { throw CaptureError.unsupportedFormat }
        return input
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
