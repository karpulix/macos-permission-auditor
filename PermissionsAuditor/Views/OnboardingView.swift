import SwiftUI

/// Shown when Full Disk Access is missing — explains why and links to Settings (LOGIC §8).
struct OnboardingView: View {
    var onRecheck: () async -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 60))
                .foregroundStyle(.tint)

            Text("Full Disk Access Required")
                .font(.title.bold())

            Text("""
            To list the permissions granted to other applications, this app reads the system \
            privacy (TCC) databases. macOS protects those files, so \(Bundle.main.displayName) needs \
            Full Disk Access.
            """)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 440)

            HStack(spacing: 12) {
                Button {
                    FullDiskAccess.openSettings()
                } label: {
                    Label("Open Full Disk Access Settings", systemImage: "gearshape")
                }
                .buttonStyle(.glassProminent)

                Button {
                    Task { await onRecheck() }
                } label: {
                    Label("Re-check", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
            }

            Text("Enable “\(Bundle.main.displayName)” in the list, then click Re-check.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
