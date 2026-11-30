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
                Text("Allow these now so recording starts the moment a call does, with nothing to approve mid-meeting.")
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
                if !permissions.allGranted {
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
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .notAsked:
                Button("Allow") { Task { await permissions.request(kind) } }
            case .denied:
                Button("Open Settings") { permissions.openSettings(kind) }
            }
        }
        .padding(14)
    }
}
