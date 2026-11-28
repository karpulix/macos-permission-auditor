import SwiftUI

/// Grouping of services for the filter UI and chip tint (LOGIC §4.1).
enum ServiceCategory: String, CaseIterable, Codable, Hashable {
    case media
    case personal
    case files
    case control
    case system
    case other

    var title: String {
        switch self {
        case .media: return "Media"
        case .personal: return "Personal"
        case .files: return "Files"
        case .control: return "Control"
        case .system: return "System"
        case .other: return "Other"
        }
    }

    var color: Color {
        switch self {
        case .media: return .pink
        case .personal: return .blue
        case .files: return .orange
        case .control: return .purple
        case .system: return .teal
        case .other: return .gray
        }
    }

    /// Stable order for grouped display.
    var sortIndex: Int {
        switch self {
        case .media: return 0
        case .personal: return 1
        case .files: return 2
        case .control: return 3
        case .system: return 4
        case .other: return 5
        }
    }
}

/// Display metadata for a TCC service (LOGIC §4).
struct ServiceInfo: Hashable {
    let service: String        // raw kTCCService*
    let displayName: String
    let symbol: String         // SF Symbol
    let category: ServiceCategory
    let settingsAnchor: String // System Settings anchor, e.g. "Privacy_Camera" ("" = root)
}

/// Static catalog mapping kTCCService* -> ServiceInfo, with a fallback for unknowns.
enum ServiceCatalog {
    static func info(for service: String) -> ServiceInfo {
        if let known = table[service] { return known }
        // Fallback for services not in the table (LOGIC §4).
        let cleaned = service
            .replacingOccurrences(of: "kTCCService", with: "")
        return ServiceInfo(
            service: service,
            displayName: prettify(cleaned),
            symbol: "lock",
            category: .other,
            settingsAnchor: ""
        )
    }

    /// All known services, for reference / debugging.
    static var allKnown: [ServiceInfo] { Array(table.values) }

    /// Insert spaces before capital letters: "ScreenCapture" -> "Screen Capture".
    private static func prettify(_ s: String) -> String {
        guard !s.isEmpty else { return "Unknown" }
        var out = ""
        for (i, ch) in s.enumerated() {
            if i > 0, ch.isUppercase { out.append(" ") }
            out.append(ch)
        }
        return out
    }

    private static func make(_ service: String, _ name: String, _ cat: ServiceCategory,
                             _ symbol: String, _ anchor: String) -> (String, ServiceInfo) {
        (service, ServiceInfo(service: service, displayName: name, symbol: symbol,
                              category: cat, settingsAnchor: anchor))
    }

    static let table: [String: ServiceInfo] = Dictionary(uniqueKeysWithValues: [
        make("kTCCServiceCamera", "Camera", .media, "camera", "Privacy_Camera"),
        make("kTCCServiceMicrophone", "Microphone", .media, "mic", "Privacy_Microphone"),
        make("kTCCServiceScreenCapture", "Screen Recording", .system, "rectangle.dashed.badge.record", "Privacy_ScreenCapture"),
        make("kTCCServiceAccessibility", "Accessibility", .control, "accessibility", "Privacy_Accessibility"),
        make("kTCCServiceSystemPolicyAllFiles", "Full Disk Access", .files, "externaldrive", "Privacy_AllFiles"),
        make("kTCCServiceListenEvent", "Input Monitoring", .control, "keyboard", "Privacy_ListenEvent"),
        make("kTCCServicePostEvent", "Send Input Events", .control, "keyboard.badge.ellipsis", "Privacy_Accessibility"),
        make("kTCCServiceDeveloperTool", "Developer Tools", .system, "hammer", "Privacy_DevTools"),
        make("kTCCServiceAppleEvents", "Automation", .control, "gearshape.2", "Privacy_Automation"),
        make("kTCCServiceAddressBook", "Contacts", .personal, "person.crop.circle", "Privacy_Contacts"),
        make("kTCCServiceContactsFull", "Contacts (Full)", .personal, "person.crop.circle", "Privacy_Contacts"),
        make("kTCCServiceContactsLimited", "Contacts (Limited)", .personal, "person.crop.circle.badge.minus", "Privacy_Contacts"),
        make("kTCCServiceCalendar", "Calendar", .personal, "calendar", "Privacy_Calendars"),
        make("kTCCServiceReminders", "Reminders", .personal, "checklist", "Privacy_Reminders"),
        make("kTCCServicePhotos", "Photos", .personal, "photo", "Privacy_Photos"),
        make("kTCCServicePhotosAdd", "Photos (Add Only)", .personal, "photo.badge.plus", "Privacy_Photos"),
        make("kTCCServiceMediaLibrary", "Media & Apple Music", .media, "music.note", "Privacy_Media"),
        make("kTCCServiceMotion", "Motion & Fitness", .personal, "figure.walk", "Privacy_Motion"),
        make("kTCCServiceLocation", "Location", .personal, "location", "Privacy_LocationServices"),
        make("kTCCServiceLiverpool", "Location", .personal, "location", "Privacy_LocationServices"),
        make("kTCCServiceUbiquity", "iCloud", .personal, "icloud", ""),
        make("kTCCServiceShareKit", "Sharing", .personal, "square.and.arrow.up", ""),
        make("kTCCServiceSpeechRecognition", "Speech Recognition", .media, "waveform", "Privacy_SpeechRecognition"),
        make("kTCCServiceBluetoothAlways", "Bluetooth", .system, "dot.radiowaves.right", "Privacy_Bluetooth"),
        make("kTCCServiceWillow", "Home (HomeKit)", .personal, "house", "Privacy_HomeKit"),
        make("kTCCServiceFocusStatus", "Focus Status", .personal, "moon", "Privacy_FocusStatus"),
        make("kTCCServiceSystemPolicyDesktopFolder", "Desktop Folder", .files, "menubar.dock.rectangle", "Privacy_DesktopFolder"),
        make("kTCCServiceSystemPolicyDocumentsFolder", "Documents Folder", .files, "doc", "Privacy_DocumentsFolder"),
        make("kTCCServiceSystemPolicyDownloadsFolder", "Downloads Folder", .files, "arrow.down.circle", "Privacy_DownloadsFolder"),
        make("kTCCServiceSystemPolicyNetworkVolumes", "Network Volumes", .files, "network", "Privacy_NetworkVolumes"),
        make("kTCCServiceSystemPolicyRemovableVolumes", "Removable Volumes", .files, "externaldrive.badge.minus", "Privacy_RemovableVolumes"),
        make("kTCCServiceSystemPolicySysAdminFiles", "Admin Files", .files, "lock.doc", "Privacy_AllFiles"),

        // Codenames & less-obvious services.
        make("kTCCServiceFileProviderDomain", "File Provider", .files, "folder.badge.gearshape", ""),
        make("kTCCServiceFileProviderPresence", "File Provider Presence", .files, "folder.badge.person.crop", ""),
        make("kTCCServiceNearbyInteraction", "Nearby Interaction", .system, "dot.radiowaves.left.and.right", ""),
        make("kTCCServiceUserTracking", "App Tracking", .personal, "hand.raised", ""),
        make("kTCCServiceEndpointSecurityClient", "Endpoint Security", .system, "shield.lefthalf.filled", ""),
        make("kTCCServiceSiri", "Siri", .personal, "waveform", ""),
        make("kTCCServiceGameCenterFriends", "Game Center Friends", .personal, "gamecontroller", ""),
        make("kTCCServiceCalendarsFull", "Calendar (Full)", .personal, "calendar", "Privacy_Calendars"),
        make("kTCCServiceCalendarsWriteOnly", "Calendar (Write Only)", .personal, "calendar.badge.plus", "Privacy_Calendars"),
        make("kTCCServiceRemindersFull", "Reminders (Full)", .personal, "checklist", "Privacy_Reminders"),
        make("kTCCServiceWebBrowserPublicKeyCredential", "Passkey Access", .system, "key", ""),
    ])
}
