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

    static func downloadPlaceholders(in library: Library) {
        let manager = FileManager.default
        guard let walker = manager.enumerator(at: library.root, includingPropertiesForKeys: nil, options: []) else { return }
        for case let url as URL in walker {
            let name = url.lastPathComponent
            guard name.hasPrefix("."), name.hasSuffix(".icloud") else { continue }
            let original = url.deletingLastPathComponent().appending(path: String(name.dropFirst().dropLast(".icloud".count)))
            try? manager.startDownloadingUbiquitousItem(at: original)
        }
    }

    static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        ProcessInfo.processInfo.hostName
        #endif
    }
}
