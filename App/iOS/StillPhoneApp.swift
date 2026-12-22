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
    struct Entry: Identifiable, Sendable {
        let meeting: Meeting
        let transcript: Transcript?
        var id: String { meeting.id }
        var status: MeetingStatus { MeetingStatus(meeting: meeting, transcript: transcript) }
    }

    private(set) var meetings: [Entry] = []
    private(set) var recording: Meeting?
    private(set) var error: String?
    private(set) var pendingSave: Meeting?
    private let microphone = MicrophoneRecorder()
    private var starting = false
    private var refreshGeneration = 0

    func observeLibrary() async {
        if library == nil { library = await LibraryAccess.open() }
        guard library != nil, !Task.isCancelled else { return }
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K IN %@", NSMetadataItemFSNameKey, ["meeting.json", "transcript.json"])
        let center = NotificationCenter.default
        let observers = [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate].map { name in
            center.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                Task { await self?.refresh() }
            }
        }
        let observing = query.start()
        defer {
            if observing { query.stop() }
            for observer in observers { center.removeObserver(observer) }
        }
        await refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { await refresh() }
        }
    }

    func refresh() async {
        guard let library else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        let snapshot = await Task.detached(priority: .utility) {
            LibraryAccess.downloadMeetingMetadata(in: library)
            return library.meetings().map { Entry(meeting: $0, transcript: library.transcript(of: $0.id)) }
        }.value
        if generation == refreshGeneration && !Task.isCancelled { meetings = snapshot }
    }

    func toggleRecording() async {
        if pendingSave != nil {
            await retrySave()
        } else if recording == nil {
            await startRecording()
        } else {
            await stopRecording()
        }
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
                tracks: [track],
                recordedWith: LibraryAccess.appVersion
            )
            try library.create(meeting)
            do {
                try microphone.start(writingTo: try library.audio(of: track, in: meeting))
            } catch {
                var failed = meeting
                failed.close(at: Date(), audioReadable: false)
                try? library.save(failed)
                throw error
            }
            recording = meeting
            error = nil
            keepAudioFlowing()
            await refresh()
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            self.error = "Recording did not start: \(error.localizedDescription)"
            await refresh()
        }
    }

    private func keepAudioFlowing() {
        Task {
            while recording != nil {
                microphone.restartIfStalled(after: 3)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func stopRecording() async {
        guard var meeting = recording else { return }
        let receivedAudio = microphone.stop() != nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        meeting.close(at: Date(), audioReadable: receivedAudio)
        recording = nil
        pendingSave = meeting
        await retrySave()
    }

    private func retrySave() async {
        guard let pendingSave, let library else { return }
        do {
            try library.save(pendingSave)
            self.pendingSave = nil
            error = nil
            await refresh()
        } catch {
            self.error = "Still could not save the recording. Select Retry Save to try again."
        }
    }
}

struct MeetingsScreen: View {
    let model: PhoneModel
    @Environment(\.scenePhase) private var scenePhase

    private var recordAction: String {
        if model.pendingSave != nil { return "Retry Save" }
        return model.recording == nil ? "Record Meeting" : "Stop Recording"
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = model.error {
                    Text(error).foregroundStyle(.red)
                }
                ForEach(model.meetings) { entry in
                    NavigationLink {
                        if let current = model.meetings.first(where: { $0.id == entry.id }) {
                            TranscriptView(meeting: current.meeting, transcript: current.transcript, status: current.status)
                        }
                    } label: {
                        MeetingRow(meeting: entry.meeting, status: entry.status)
                    }
                }
            }
            .overlay {
                if model.meetings.isEmpty {
                    ContentUnavailableView("No Meetings", systemImage: "waveform", description: Text("Calls recorded on your Mac and meetings you record here show up in this list."))
                }
            }
            .refreshable { await model.refresh() }
            .navigationTitle("Still")
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await model.toggleRecording() }
                } label: {
                    Label(recordAction, systemImage: model.recording == nil ? "record.circle" : "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.recording == nil ? .accentColor : .red)
                .controlSize(.large)
                .padding()
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.observeLibrary() }
        }
    }
}
