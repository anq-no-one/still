import Combine
import SwiftUI

struct OnboardingView: View {
    let permissions: Permissions
    @Environment(\.dismiss) private var dismiss
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set up Still").font(.largeTitle.bold())
                Text("Check permissions now so Still can start recording when a call starts.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Permissions.Kind.allCases) { kind in
                    row(kind)
                    if kind != Permissions.Kind.allCases.last { Divider() }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                if permissions.status[.accessibility] != .granted {
                    Text("macOS may ask you to reopen Still after you allow Speaker Names.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button(permissions.allGranted ? "Done" : "Not Now") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(width: 520)
        .onReceive(timer) { _ in permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in permissions.refresh() }
    }

    private func row(_ kind: Permissions.Kind) -> some View {
        let status = permissions.status[kind] ?? .notAsked
        return HStack(spacing: 14) {
            Image(systemName: kind.symbol).font(.title2).frame(width: 32).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.headline)
                Text(kind.reason).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            switch status {
            case .granted:
                if kind == .systemAudio {
                    VStack(alignment: .trailing, spacing: 6) {
                        Label("Verified", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("Check Again") { Task { await permissions.request(kind) } }
                            .accessibilityLabel("Check Call Audio Again")
                    }
                } else {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            case .notAsked:
                Button("Allow") { Task { await permissions.request(kind) } }
                    .accessibilityLabel("Allow \(kind.title)")
            case .denied:
                Button("Open Settings") { permissions.openSettings(kind) }
                    .accessibilityLabel("Open \(kind.title) Settings")
            case .unchecked:
                Button("Check Access") { Task { await permissions.request(kind) } }
                    .accessibilityLabel("Check Call Audio Access")
            case .checking:
                ProgressView().controlSize(.small).accessibilityLabel("Checking Call Audio Access")
            case .unverified:
                VStack(alignment: .trailing, spacing: 6) {
                    Text("Could not verify access").font(.callout).foregroundStyle(.secondary)
                    Button("Open Settings") { permissions.openSettings(kind) }
                        .accessibilityLabel("Open Call Audio Settings")
                    Button("Check Again") { Task { await permissions.request(kind) } }
                        .accessibilityLabel("Check Call Audio Again")
                }
            }
        }
        .padding(14)
    }
}
