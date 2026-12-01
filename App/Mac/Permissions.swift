import AppKit
import AVFoundation
import Observation
import StillCapture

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
            case .systemAudio: "Privacy_ScreenCapture"
            case .accessibility: "Privacy_Accessibility"
            }
        }
    }

    enum Status { case granted, notAsked, denied, unchecked, checking, unverified }

    private(set) var status: [Kind: Status] = [.systemAudio: .unchecked]
    private var didVerifyCallAudio = UserDefaults.standard.bool(forKey: "didVerifyCallAudio")

    init() { refresh() }

    var allGranted: Bool { Kind.allCases.allSatisfy { status[$0] == .granted } }
    var needsSetup: Bool {
        !didVerifyCallAudio || status[.microphone] != .granted || status[.accessibility] != .granted
    }

    func refresh() {
        status[.microphone] = switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .notAsked
        }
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
            guard status[.systemAudio] != .checking else { return }
            status[.systemAudio] = .checking
            let verified = await CallAudioAccess.verify()
            status[.systemAudio] = verified ? .granted : .unverified
            didVerifyCallAudio = verified
            UserDefaults.standard.set(verified, forKey: "didVerifyCallAudio")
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
}
