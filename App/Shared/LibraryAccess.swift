import Foundation
import StillCore

enum LibraryAccess {
    static func open() async -> Library {
        let root = await Task.detached(priority: .utility) {
            if ProcessInfo.processInfo.environment["STILL_LIBRARY"]?.isEmpty != false,
               let container = FileManager.default.url(forUbiquityContainerIdentifier: LibraryLocation.containerID) {
                return LibraryLocation.inside(container)
            }
            return LibraryLocation.resolve()
        }.value
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return Library(root: root)
    }

    #if os(iOS)
    static func downloadMeetingMetadata(in library: Library) {
        let manager = FileManager.default
        guard let walker = manager.enumerator(at: library.root, includingPropertiesForKeys: nil, options: []) else { return }
        let placeholders = Set([".meeting.json.icloud", ".transcript.json.icloud"])
        for case let url as URL in walker where placeholders.contains(url.lastPathComponent) {
            let name = url.lastPathComponent.dropFirst().dropLast(".icloud".count)
            let original = url.deletingLastPathComponent().appending(path: String(name))
            try? manager.startDownloadingUbiquitousItem(at: original)
        }
    }
    #endif

    static var appVersion: String {
        AppVersion.describe(Bundle.main.infoDictionary ?? [:])
    }

    static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        ProcessInfo.processInfo.hostName
        #endif
    }
}
