import Foundation

public enum AppVersion {
    public static func describe(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
        guard let build = info["CFBundleVersion"] as? String else { return "Still \(version)" }
        return "Still \(version) (\(build))"
    }
}
