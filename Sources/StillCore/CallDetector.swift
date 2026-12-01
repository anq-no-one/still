import Foundation

public struct CallApp: Sendable, Equatable, Identifiable {
    public var id: String { bundleID }

    public let bundleID: String
    public let name: String
    public let audioProcesses: [String]
    public let isBrowser: Bool

    public init(bundleID: String, name: String, audioProcesses: [String] = [], isBrowser: Bool = false) {
        self.bundleID = bundleID
        self.name = name
        self.audioProcesses = audioProcesses
        self.isBrowser = isBrowser
    }

    public var processBundleIDs: [String] { [bundleID] + audioProcesses }

    public func owns(_ processBundleID: String) -> Bool {
        processBundleIDs.contains { processBundleID == $0 || processBundleID.hasPrefix($0 + ".") }
    }

    public func meetingTitle(at date: Date) -> String {
        let when = date.formatted(date: .abbreviated, time: .shortened)
        return self == .manual ? "Call, \(when)" : "\(name) call, \(when)"
    }

    public static let manual = CallApp(bundleID: "", name: "Call")

    public static let teams = CallApp(bundleID: "com.microsoft.teams2", name: "Microsoft Teams")

    public static let known: [CallApp] = [
        teams,
        CallApp(bundleID: "us.zoom.xos", name: "Zoom"),
        CallApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
        CallApp(bundleID: "Cisco-Systems.Spark", name: "Webex"),
        CallApp(bundleID: "com.apple.FaceTime", name: "FaceTime", audioProcesses: ["com.apple.avconferenced"]),
        CallApp(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp"),
        CallApp(bundleID: "ru.keepcoder.Telegram", name: "Telegram"),
        CallApp(bundleID: "com.hnc.Discord", name: "Discord"),
        CallApp(bundleID: "com.google.Chrome", name: "Google Chrome", isBrowser: true),
        CallApp(bundleID: "company.thebrowser.Browser", name: "Arc", isBrowser: true),
        CallApp(bundleID: "com.microsoft.edgemac", name: "Microsoft Edge", isBrowser: true),
        CallApp(bundleID: "com.brave.Browser", name: "Brave", isBrowser: true),
        CallApp(bundleID: "com.apple.Safari", name: "Safari", audioProcesses: ["com.apple.WebKit"], isBrowser: true),
    ]

    public static func owner(of processBundleID: String, in apps: [CallApp] = known) -> CallApp? {
        apps.first { $0.owns(processBundleID) }
    }
}

public struct AudioProcessActivity: Equatable, Sendable {
    public let bundleID: String
    public let usesMicrophone: Bool
    public let playsAudio: Bool

    public init(bundleID: String, usesMicrophone: Bool, playsAudio: Bool) {
        self.bundleID = bundleID
        self.usesMicrophone = usesMicrophone
        self.playsAudio = playsAudio
    }
}

public struct CallDetector: Sendable {
    public enum Event: Equatable, Sendable {
        case started(CallApp)
        case ended(CallApp)
    }

    private let apps: [CallApp]
    private let releaseGrace: TimeInterval
    private var lastHeld: [String: Date] = [:]

    public init(apps: [CallApp] = CallApp.known, releaseGrace: TimeInterval = 8) {
        self.apps = apps
        self.releaseGrace = releaseGrace
    }

    public var activeCalls: [CallApp] {
        apps.filter { lastHeld[$0.bundleID] != nil }
    }

    public mutating func observe(_ activity: [AudioProcessActivity], meetingTabOpen: Bool, at now: Date) -> [Event] {
        var holding = Set<String>()
        var playing = Set<String>()
        for process in activity {
            guard let app = CallApp.owner(of: process.bundleID, in: apps) else { continue }
            if process.usesMicrophone { holding.insert(app.bundleID) }
            if process.playsAudio { playing.insert(app.bundleID) }
        }

        var events: [Event] = []
        for app in apps where holding.contains(app.bundleID) {
            if lastHeld[app.bundleID] != nil {
                lastHeld[app.bundleID] = now
            } else if playing.contains(app.bundleID), !app.isBrowser || meetingTabOpen {
                lastHeld[app.bundleID] = now
                events.append(.started(app))
            }
        }
        for app in apps {
            guard let held = lastHeld[app.bundleID], !holding.contains(app.bundleID),
                  now.timeIntervalSince(held) >= releaseGrace
            else { continue }
            lastHeld[app.bundleID] = nil
            events.append(.ended(app))
        }
        return events
    }
}
