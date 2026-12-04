import Foundation
import OSLog
@preconcurrency import Sentry

@MainActor
enum Diagnostics {
    private nonisolated static let preference = "shareDiagnostics"
    private static let logger = Logger(subsystem: "com.andrii.still", category: "recording")

    enum Stage: String {
        case startRequested = "start_requested"
        case microphoneDenied = "microphone_denied"
        case microphoneStarting = "microphone_starting"
        case systemAudioStarting = "system_audio_starting"
        case systemAudioFailed = "system_audio_failed"
        case microphoneRestarted = "microphone_restarted"
        case systemAudioRestarted = "system_audio_restarted"
        case recordingStarted = "recording_started"
        case startFailed = "start_failed"
        case stopRequested = "stop_requested"
        case recordingSaved = "recording_saved"
        case saveFailed = "save_failed"
        case transcriptionFailed = "transcription_failed"
    }

    private static var dsn: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "StillSentryDSN") as? String,
              let url = URLComponents(string: value), url.user?.isEmpty == false, url.host != nil
        else { return nil }
        #if DEBUG
        if url.scheme == "http", url.host == "127.0.0.1" { return value }
        #endif
        return url.scheme == "https" ? value : nil
    }

    static var canShare: Bool { dsn != nil }

    static var sharingEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: preference) }
        set {
            UserDefaults.standard.set(newValue, forKey: preference)
            if newValue {
                start()
            } else if SentrySDK.isEnabled {
                SentrySDK.close()
            }
        }
    }

    static func start() {
        guard sharingEnabled, let dsn, !SentrySDK.isEnabled else { return }
        let options = Options()
        options.dsn = dsn
        options.enableCrashHandler = true
        options.enableMemoryIntrospection = false
        options.sendDefaultPii = false
        options.enableSwizzling = false
        options.enableAutoBreadcrumbTracking = false
        options.enableNetworkBreadcrumbs = false
        options.enableNetworkTracking = false
        options.enableCaptureFailedRequests = false
        options.enableAutoPerformanceTracing = false
        options.enableAppHangTracking = false
        options.enableAutoSessionTracking = false
        options.sendClientReports = false
        options.enableMetrics = true
        options.shutdownTimeInterval = 0
        options.beforeSend = { @Sendable event in
            guard UserDefaults.standard.bool(forKey: preference) else { return nil }
            event.user = nil
            event.serverName = nil
            event.request = nil
            event.context?["app"]?.removeValue(forKey: "device_app_hash")
            for image in event.debugMeta ?? [] {
                image.codeFile = redactHomePath(image.codeFile)
            }
            let stacks = (event.threads ?? []).compactMap(\.stacktrace)
                + (event.exceptions ?? []).compactMap(\.stacktrace)
                + [event.stacktrace].compactMap { $0 }
            for stack in stacks {
                for frame in stack.frames {
                    frame.package = redactHomePath(frame.package)
                    frame.fileName = redactHomePath(frame.fileName)
                }
            }
            return event
        }
        SentrySDK.start(options: options)
    }

    private nonisolated static func redactHomePath(_ path: String?) -> String? {
        guard let path, path.contains("/Users/") else { return path }
        return (path as NSString).lastPathComponent
    }

    static func record(_ stage: Stage, errorCode: Int? = nil) {
        let level: SentryLevel
        if let errorCode {
            logger.error("\(stage.rawValue, privacy: .public) code=\(errorCode, privacy: .public)")
            level = .error
        } else {
            logger.notice("\(stage.rawValue, privacy: .public)")
            level = .info
        }
        guard SentrySDK.isEnabled else { return }
        let crumb = Breadcrumb(level: level, category: "recording")
        crumb.message = stage.rawValue
        if let errorCode { crumb.setData(value: errorCode, key: "code") }
        SentrySDK.addBreadcrumb(crumb)

        switch stage {
        case .recordingStarted, .recordingSaved, .microphoneDenied,
             .systemAudioFailed, .startFailed, .saveFailed, .transcriptionFailed:
            SentrySDK.metrics.count("still.\(stage.rawValue)")
        default:
            break
        }

        if let errorCode {
            let event = Event(level: .error)
            event.message = SentryMessage(formatted: "Still recording: \(stage.rawValue)")
            event.tags = ["stage": stage.rawValue, "code": String(errorCode)]
            _ = SentrySDK.capture(event: event)
        }
    }
}
