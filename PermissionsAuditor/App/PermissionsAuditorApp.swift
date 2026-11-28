import SwiftUI

@main
struct PermissionsAuditorApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 760, minHeight: 480)
        }
        .windowResizability(.contentMinSize)
    }
}

extension Bundle {
    /// "Permissions Auditor", or "Permissions Auditor Dev" for Debug builds (`APP_DISPLAY_NAME` in
    /// project.yml) — the name the user sees in System Settings → Full Disk Access.
    var displayName: String {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Permissions Auditor"
    }
}
