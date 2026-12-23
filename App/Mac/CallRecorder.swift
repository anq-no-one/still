import AppKit
import AVFoundation
import Foundation
import Observation
import StillCapture
import StillCore

@MainActor
@Observable
final class CallRecorder {
    enum State: Equatable {
        case idle
        case recording(app: String, since: Date)
    }

    private(set) var state = State.idle
    private(set) var lastError: String?
    var automatic: Bool {
        didSet { UserDefaults.standard.set(automatic, forKey: "automatic") }
    }
    var ownerName: String {
        didSet { UserDefaults.standard.set(ownerName, forKey: "ownerName") }
    }

    private let library: Library
    private let bridge = CaptionBridge()
    private var detector = CallDetector()
    private var poll: Task<Void, Never>?
    private var session: Session?
    private var starting = false
    var onRecordingWillStart: (() -> Void)?
    var onMeetingFinished: (() -> Void)?

    init(library: Library) {
        self.library = library
        automatic = UserDefaults.standard.object(forKey: "automatic") as? Bool ?? true
        ownerName = UserDefaults.standard.string(forKey: "ownerName") ?? ""
        try? bridge.start()
    }

    var isRecording: Bool { session != nil }
    var needsAttention: Bool { isRecording && lastError != nil }
    var hasRecordingWork: Bool { starting || isRecording }

    func watch() {
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(self?.session == nil ? 2 : 1))
            }
        }
    }

    func startManually() {
        guard session == nil else { return }
        let app = detector.activeCalls.first ?? .manual
        Task { await begin(app) }
    }

    func stop() {
        Task { await end() }
    }

    private func tick() async {
        let activity = await Task.detached(priority: .utility) { AudioActivity.current() }.value
        let report = bridge.report()
        let meetingTab = report?.inMeeting ?? browserShowsMeet(activity)
        for event in detector.observe(activity, meetingTabOpen: meetingTab, at: Date()) {
            switch event {
            case .started(let app) where automatic && session == nil:
                await begin(app)
            case .ended(let app) where session?.app == app:
                await end()
            default:
                break
            }
        }
        session?.readCaptions(from: report)
        if let session {
            session.keepAudioFlowing()
            lastError = session.audioWarning ?? session.captionWarning
        }
    }

    private func browserShowsMeet(_ activity: [AudioProcessActivity]) -> Bool {
        guard Accessibility.isTrusted else { return false }
        return CallApp.known.filter(\.isBrowser).contains { app in
            activity.contains { app.owns($0.bundleID) && $0.usesMicrophone }
                && NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
                    .contains { MeetCaptionReader.meetingTabOpen(pid: $0.processIdentifier) }
        }
    }

    private func begin(_ app: CallApp) async {
        guard session == nil, !starting else { return }
        starting = true
        defer { starting = false }
        Diagnostics.record(.startRequested)
        guard await MicrophoneRecorder.requestAccess() else {
            Diagnostics.record(.microphoneDenied)
            lastError = "Still has no access to the microphone."
            return
        }
        onRecordingWillStart?()
        do {
            let session = try Session(app: app, library: library, ownerName: ownerName.isEmpty ? nil : ownerName, activity: AudioActivity.current())
            self.session = session
            state = .recording(app: app.name, since: session.meeting.startedAt)
            lastError = nil
            Diagnostics.record(.recordingStarted)
        } catch {
            Diagnostics.record(.startFailed, errorCode: (error as NSError).code)
            lastError = "Recording did not start: \(error)"
        }
    }

    private func end() async {
        guard let session else { return }
        Diagnostics.record(.stopRequested)
        self.session = nil
        state = .idle
        lastError = nil
        do {
            try session.finish()
            Diagnostics.record(.recordingSaved)
        } catch {
            Diagnostics.record(.saveFailed, errorCode: (error as NSError).code)
            lastError = "The recording was not saved: \(error)"
        }
        onMeetingFinished?()
    }
}

@MainActor
private final class Session {
    let app: CallApp
    private(set) var meeting: Meeting
    private let library: Library
    private let startHostTime = mach_absolute_time()
    private let microphone = MicrophoneRecorder()
    private let tap = ProcessTapRecorder()
    private let cues: CueWriter
    private var tracker: CaptionTracker?
    private var reader: CaptionReader?
    private var captionsRequested = false
    private var captionsReceived = false
    private(set) var captionWarning: String?
    private static let captionLimit: TimeInterval = 60
    private static let stallLimit: TimeInterval = 3
    private static let warningLimit: TimeInterval = 10

    var audioWarning: String? {
        guard recordsCallAudio, tap.secondsWithoutAudio() > Self.warningLimit else { return nil }
        return "Still does not receive the call audio. Check the sound output."
    }

    private var recordsCallAudio: Bool {
        meeting.tracks.contains { $0.role == .others }
    }

    init(app: CallApp, library: Library, ownerName: String?, activity: [AudioProcessActivity]) throws {
        self.app = app
        self.library = library
        let start = Date()
        meeting = Meeting(
            id: Meeting.makeID(startedAt: start, app: app.name),
            title: app.meetingTitle(at: start),
            app: app.name,
            startedAt: start,
            recordedOn: LibraryAccess.deviceName,
            ownerName: ownerName,
            recordedWith: LibraryAccess.appVersion
        )
        let me = Track(role: .me, file: "me.caf", startOffset: 0)
        meeting.tracks = [me]
        try library.create(meeting)
        cues = try library.cueWriter(for: meeting.id)

        Diagnostics.record(.microphoneStarting)
        try microphone.start(writingTo: try library.audio(of: me, in: meeting))

        if !app.bundleID.isEmpty {
            let others = Track(role: .others, file: "others.caf", startOffset: 0)
            let bundleIDs = Set(app.processBundleIDs + activity.map(\.bundleID).filter(app.owns))
            Diagnostics.record(.systemAudioStarting)
            do {
                try tap.start(bundleIDs: bundleIDs.sorted(), writingTo: try library.audio(of: others, in: meeting))
                meeting.tracks.append(others)
            } catch {
                Diagnostics.record(.systemAudioFailed, errorCode: Self.code(of: error))
            }
        }
        do {
            try library.save(meeting)
        } catch {
            _ = microphone.stop()
            _ = tap.stop()
            throw error
        }
    }

    func readCaptions(from report: ExtensionReport?) {
        let now = elapsed(mach_absolute_time())
        captionWarning = nil
        if app.isBrowser, let report {
            if report.inMeeting, let title = report.title, !title.isEmpty, meeting.title != title {
                meeting.title = title
            }
            observe(report.rows, source: .meetCaptions, at: now)
            captionWarning = report.inMeeting && !captionsReceived && now >= Self.captionLimit
                ? "Turn on captions in Meet to get speaker names."
                : nil
            return
        }
        if app.isBrowser, app.bundleID != "com.apple.Safari", !captionsReceived, now >= Self.captionLimit {
            captionWarning = "No speaker names: the Still extension does not answer. Reload it in this browser profile, then reload Meet."
        }
        guard Accessibility.isTrusted, let reader = currentReader() else { return }
        let rows = reader.rows()
        if rows.isEmpty, !captionsRequested, now > 5 {
            captionsRequested = true
            reader.turnCaptionsOn()
        }
        observe(rows, source: reader.source, at: now)
    }

    func keepAudioFlowing() {
        if microphone.restartIfStalled(after: Self.stallLimit) {
            Diagnostics.record(.microphoneRestarted)
        }
        guard recordsCallAudio else { return }
        do {
            if try tap.restartIfStalled(after: Self.stallLimit) {
                Diagnostics.record(.systemAudioRestarted)
            }
        } catch {
            Diagnostics.record(.systemAudioFailed, errorCode: Self.code(of: error))
        }
    }

    func finish() throws {
        if let tracker {
            var tracker = tracker
            tracker.finish().forEach(cues.append)
        }
        let micStart = microphone.stop()
        let tapStart = tap.stop()
        meeting.tracks = meeting.tracks.compactMap { track in
            var track = track
            guard let first = track.role == .me ? micStart : tapStart else { return nil }
            track.startOffset = elapsed(first)
            return track
        }
        meeting.close(at: Date(), audioReadable: !meeting.tracks.isEmpty)
        try library.save(meeting)
    }

    private func observe(_ rows: [CaptionRow], source: Cue.Source, at now: TimeInterval) {
        if !rows.isEmpty { captionsReceived = true }
        var tracker = tracker ?? CaptionTracker(source: source)
        tracker.observe(rows, at: now).forEach(cues.append)
        self.tracker = tracker
    }

    private func currentReader() -> CaptionReader? {
        if let reader { return reader }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first?.processIdentifier else { return nil }
        if app == .teams {
            reader = TeamsCaptionReader(pid: pid)
        } else if app.isBrowser {
            reader = MeetCaptionReader(pid: pid)
        }
        return reader
    }

    private static func code(of error: Error) -> Int {
        if case CaptureError.coreAudio(_, let status) = error { return Int(status) }
        return (error as NSError).code
    }

    private func elapsed(_ hostTime: UInt64) -> TimeInterval {
        AVAudioTime.seconds(forHostTime: hostTime) - AVAudioTime.seconds(forHostTime: startHostTime)
    }
}
