import AVFoundation
import Observation
import StillCapture
import StillCore
import SwiftUI

@main
struct StillPhoneApp: App {
    @State private var model = PhoneModel()

    var body: some Scene {
        WindowGroup {
            MeetingsScreen(model: model)
        }
    }
}

@MainActor
@Observable
final class PhoneModel {
    private(set) var library: Library?
    private(set) var meetings: [Meeting] = []
    private(set) var recording: Meeting?
    private(set) var error: String?
    private let microphone = MicrophoneRecorder()
    private var starting = false

    init() {
        Task {
            library = await LibraryAccess.open()
            refresh()
        }
    }

    func refresh() {
        guard let library else { return }
        LibraryAccess.downloadPlaceholders(in: library)
        meetings = library.meetings()
    }

    func transcript(of meeting: Meeting) -> Transcript? {
        library?.transcript(of: meeting.id)
    }

    func toggleRecording() async {
        if recording == nil { await startRecording() } else { stopRecording() }
    }

    private func startRecording() async {
        guard let library, !starting else { return }
        starting = true
        defer { starting = false }
        guard await MicrophoneRecorder.requestAccess() else {
            error = "Allow the microphone for Still in Settings."
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let start = Date()
            let track = Track(role: .room, file: "room.caf", startOffset: 0)
            let meeting = Meeting(
                id: Meeting.makeID(startedAt: start, app: "In person"),
                title: "Meeting, \(start.formatted(date: .abbreviated, time: .shortened))",
                app: "In person",
                startedAt: start,
                recordedOn: UIDevice.current.name,
                tracks: [track]
            )
            try library.create(meeting)
            try microphone.start(writingTo: try library.audio(of: track, in: meeting))
            recording = meeting
            error = nil
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            self.error = "Recording did not start: \(error.localizedDescription)"
        }
    }

    private func stopRecording() {
        guard var meeting = recording, let library else { return }
        _ = microphone.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        meeting.endedAt = Date()
        try? library.save(meeting)
        recording = nil
        refresh()
    }
}

struct MeetingsScreen: View {
    let model: PhoneModel

    var body: some View {
        NavigationStack {
            List {
                if let error = model.error {
                    Text(error).foregroundStyle(.red)
                }
                ForEach(model.meetings) { meeting in
                    NavigationLink {
                        TranscriptView(meeting: meeting, transcript: model.transcript(of: meeting))
                    } label: {
                        MeetingRow(meeting: meeting, transcribed: model.transcript(of: meeting) != nil)
                    }
                }
            }
            .overlay {
                if model.meetings.isEmpty {
                    ContentUnavailableView("No Meetings", systemImage: "waveform", description: Text("Calls recorded on your Mac and meetings you record here show up in this list."))
                }
            }
            .refreshable { model.refresh() }
            .navigationTitle("Still")
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await model.toggleRecording() }
                } label: {
                    Label(model.recording == nil ? "Record Meeting" : "Stop Recording", systemImage: model.recording == nil ? "record.circle" : "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.recording == nil ? .accentColor : .red)
                .controlSize(.large)
                .padding()
            }
        }
    }
}
