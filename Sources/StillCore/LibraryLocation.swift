import Foundation

public enum LibraryLocation {
    public static let containerID = "iCloud.com.andrii.still"
    public static let folderName = "Meetings"

    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory),
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        if let override = environment["STILL_LIBRARY"], !override.isEmpty {
            return URL(filePath: override, directoryHint: .isDirectory)
        }
        let mobileDocuments = home.appending(path: "Library/Mobile Documents", directoryHint: .isDirectory)
        let container = mobileDocuments.appending(path: containerID.replacingOccurrences(of: ".", with: "~"), directoryHint: .isDirectory)
        if exists(container) {
            return inside(container)
        }
        return home.appending(path: "Library/Application Support/Still/\(folderName)", directoryHint: .isDirectory)
    }

    public static func inside(_ container: URL) -> URL {
        container.appending(path: folderName, directoryHint: .isDirectory)
    }
}
