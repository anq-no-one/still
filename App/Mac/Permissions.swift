import AppKit
import AVFoundation
import CoreAudio
import Observation
import StillCapture

/// The three macOS permissions Still needs before it can record a call and name who is speaking.
@MainActor
@Observable
final class Permissions {
    enum Kind: CaseIterable, Identifiable {
        case microphone, systemAudio, accessibility
        var id: Self { self }

        var title: String {
            switch self {
            case .microphone: "Microphone"
            case .systemAudio: "Call Audio"
            case .accessibility: "Speaker Names"
            }
        }

        var reason: String {
            switch self {
            case .microphone: "Records your side of the call."
            case .systemAudio: "Records the other people in the call from Teams, Meet or Zoom."
            case .accessibility: "Reads the live captions in Teams and Meet to know who says each phrase."
            }
        }

        var symbol: String {
            switch self {
            case .microphone: "mic.fill"
            case .systemAudio: "speaker.wave.2.fill"
            case .accessibility: "person.wave.2.fill"
            }
        }

        var settingsPane: String {
            switch self {
            case .microphone: "Privacy_Microphone"
            case .systemAudio: "Privacy_AudioCapture"
            case .accessibility: "Privacy_Accessibility"
            }
        }
    }

    enum Status { case granted, notAsked, denied }

    private(set) var status: [Kind: Status] = [:]

    init() { refresh() }

    var allGranted: Bool { Kind.allCases.allSatisfy { status[$0] == .granted } }

    func refresh() {
        status[.microphone] = switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .notAsked
        }
        status[.systemAudio] = Self.audioCaptureStatus()
        status[.accessibility] = Accessibility.isTrusted ? .granted : (requestedAccessibility ? .denied : .notAsked)
    }

    private var requestedAccessibility: Bool {
        get { UserDefaults.standard.bool(forKey: "requestedAccessibility") }
        set { UserDefaults.standard.set(newValue, forKey: "requestedAccessibility") }
    }

    func request(_ kind: Kind) async {
        switch kind {
        case .microphone:
            if status[.microphone] == .denied { openSettings(kind) } else { _ = await MicrophoneRecorder.requestAccess() }
        case .systemAudio:
            if status[.systemAudio] == .denied { openSettings(kind) } else { Self.promptForAudioCapture() }
        case .accessibility:
            if requestedAccessibility { openSettings(kind) }
            requestedAccessibility = true
            Accessibility.requestTrust()
        }
        refresh()
    }

    func openSettings(_ kind: Kind) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind.settingsPane)") else { return }
        NSWorkspace.shared.open(url)
    }

    // macOS has no public call to read the system-audio permission, so ask the TCC service directly.
    private static func audioCaptureStatus() -> Status {
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let symbol = dlsym(handle, "TCCAccessPreflight")
        else { return .notAsked }
        let preflight = unsafeBitCast(symbol, to: Preflight.self)
        switch preflight("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .notAsked
        }
    }

    // Creating a tap is what makes macOS show the system-audio prompt.
    private static func promptForAudioCapture() {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        if AudioHardwareCreateProcessTap(description, &tap) == noErr {
            AudioHardwareDestroyProcessTap(tap)
        }
    }
}
