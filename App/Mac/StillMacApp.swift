import AppKit
import AVFoundation
import ServiceManagement
import StillCapture
import StillCore
import SwiftUI

@main
struct StillMacApp: App {
    @State private var model = AppModel()
    @State private var updates = Updates()
    @State private var permissions = Permissions()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model, updates: updates, permissions: permissions)
        } label: {
            Image(systemName: model.recorder?.isRecording == true ? "record.circle.fill" : "waveform")
                .accessibilityLabel(model.recorder?.isRecording == true ? "Still is recording" : "Still")
        }
        .menuBarExtraStyle(.menu)

        Window("Set Up Still", id: "setup") {
            OnboardingView(permissions: permissions)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(permissions.allGranted ? .suppressed : .presented)

        Settings {
            SettingsView(model: model, updates: updates)
        }
    }
}

@MainActor
@Observable
final class AppModel {
    private(set) var library: Library?
    private(set) var recorder: CallRecorder?
    private(set) var scheduler: TranscriptionScheduler?

    init() {
        Diagnostics.start()
        Task { await start() }
    }

    private func start() async {
        let library = await LibraryAccess.open()
        library.recoverInterrupted(at: Date()) { url in
            guard let file = try? AVAudioFile(forReading: url) else { return false }
            return file.length > 0
        }
        let recorder = CallRecorder(library: library)
        let scheduler = TranscriptionScheduler(library: library) { [weak recorder] in recorder?.isRecording ?? false }
        recorder.onMeetingFinished = { [weak scheduler] in scheduler?.poke() }
        self.library = library
        self.recorder = recorder
        self.scheduler = scheduler
        recorder.watch()
        scheduler.start()
    }

    var recentMeetings: [Meeting] {
        Array((library?.meetings() ?? []).prefix(8))
    }

    func open(_ meeting: Meeting) {
        guard let library else { return }
        let folder = library.root.appending(path: meeting.id, directoryHint: .isDirectory)
        let transcript = folder.appending(path: "transcript.md")
        NSWorkspace.shared.open(FileManager.default.fileExists(atPath: transcript.path) ? transcript : folder)
    }

    func openFolder() {
        guard let library else { return }
        NSWorkspace.shared.open(library.root)
    }
}

struct MenuContent: View {
    let model: AppModel
    let updates: Updates
    let permissions: Permissions
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !permissions.allGranted {
            Button("Finish Setup…") {
                NSApp.activate()
                openWindow(id: "setup")
            }
        }
        if let recorder = model.recorder {
            switch recorder.state {
            case .idle:
                Text(recorder.automatic ? "Waiting for a call" : "Automatic recording is off")
                Button("Start Recording") { recorder.startManually() }
            case .recording(let app, let since):
                Text("Recording \(app) since \(since.formatted(date: .omitted, time: .shortened))")
                Button("Stop Recording") { recorder.stop() }
            }
            if let error = recorder.lastError {
                Text(error)
            }
            Toggle("Record Calls Automatically", isOn: Binding(get: { recorder.automatic }, set: { recorder.automatic = $0 }))
        }
        Divider()
        if let scheduler = model.scheduler {
            TranscriptionMenu(scheduler: scheduler, isRecording: model.recorder?.isRecording ?? false)
        }
        Section("Recent") {
            ForEach(model.recentMeetings) { meeting in
                Button(meeting.title) { model.open(meeting) }
            }
        }
        Button("Open Meetings Folder") { model.openFolder() }
        Divider()
        SettingsLink { Text("Settings…") }
        Button("Check for Updates…") { updates.checkNow() }
        Button("Quit Still") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

struct SettingsView: View {
    let model: AppModel
    @Bindable var updates: Updates
    @State private var trusted = Accessibility.isTrusted
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var shareDiagnostics = Diagnostics.sharingEnabled

    private var helpers: URL { Bundle.main.bundleURL.appending(path: "Contents/Helpers") }
    private var mcpCommand: String { "claude mcp add still -- \"\(helpers.appending(path: "still-mcp").path)\"" }

    var body: some View {
        Form {
            if let recorder = model.recorder {
                TextField("Your Name", text: Binding(get: { recorder.ownerName }, set: { recorder.ownerName = $0 }), prompt: Text("Shown for your voice in transcripts"))
                Toggle("Record Calls Automatically", isOn: Binding(get: { recorder.automatic }, set: { recorder.automatic = $0 }))
            }
            Toggle("Open at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    try? enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                }

            Section("Speaker Names") {
                LabeledContent("Accessibility", value: trusted ? "Allowed" : "Not allowed")
                Text("Still reads the live captions of Microsoft Teams and Google Meet to know who says each phrase.")
                    .foregroundStyle(.secondary)
                if !trusted {
                    Button("Allow Accessibility…") {
                        Accessibility.requestTrust()
                        Task {
                            try? await Task.sleep(for: .seconds(5))
                            trusted = Accessibility.isTrusted
                        }
                    }
                }
                Button("Show Google Meet Extension in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL.appending(path: "Contents/Resources/Extension")])
                }
                Text("In Chrome, Arc, Edge or Brave, open the extensions page, turn on Developer mode and load this folder.")
                    .foregroundStyle(.secondary)
            }

            Section("Updates") {
                Toggle("Check for Updates Automatically", isOn: $updates.checksAutomatically)
                Toggle("Install Updates Automatically", isOn: $updates.installsAutomatically)
                    .disabled(!updates.checksAutomatically)
                Button("Check Now") { updates.checkNow() }
            }

            if Diagnostics.canShare {
                Section("Diagnostics") {
                    Toggle("Share Crash Reports and Diagnostics", isOn: $shareDiagnostics)
                        .onChange(of: shareDiagnostics) { _, enabled in
                            Diagnostics.sharingEnabled = enabled
                        }
                    Text("Send crashes, recording stages and counts, build and system information, and a random installation identifier to Sentry. Meeting content stays private.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("AI Assistants (MCP)") {
                Text(mcpCommand)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Button("Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(mcpCommand, forType: .string)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding(.vertical)
    }
}
