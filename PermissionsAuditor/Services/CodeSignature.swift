import Foundation
import Security

/// Where a TCC client comes from, decided by its code-signing requirement.
enum AppOrigin: String, Codable, Hashable {
    case apple        // signed directly by Apple's OS chain (requirement: anchor apple)
    case thirdParty   // Developer ID / App Store (anchor apple generic + team)
    case unknown      // no usable csreq
}

/// Classifies a client by decoding the `csreq` blob TCC stored with the grant (LOGIC §4).
/// This needs no disk access and works even for orphaned grants whose binary is gone.
enum CodeSignature {

    static func classify(csreq data: Data?) -> (origin: AppOrigin, teamID: String?) {
        guard let data, !data.isEmpty else { return (.unknown, nil) }

        var requirement: SecRequirement?
        guard SecRequirementCreateWithData(data as CFData, [], &requirement) == errSecSuccess,
              let requirement else {
            return (.unknown, nil)
        }

        var cfString: CFString?
        guard SecRequirementCopyString(requirement, [], &cfString) == errSecSuccess,
              let text = cfString as String? else {
            return (.unknown, nil)
        }

        // "anchor apple generic" => any Apple-issued chain (Developer ID / App Store) = third-party.
        // "anchor apple" (without "generic") => Apple's OS signing chain = system component.
        if text.contains("anchor apple generic") {
            return (.thirdParty, teamID(in: text))
        } else if text.contains("anchor apple") {
            return (.apple, nil)
        }
        return (.unknown, nil)
    }

    /// Fallback when `csreq` is missing: evaluate the on-disk binary's live signature.
    /// Many system-inserted grants (e.g. location) carry no csreq, so we verify the
    /// actual executable against `anchor apple` (LOGIC §4).
    static func classify(binaryPath path: String) -> (origin: AppOrigin, teamID: String?) {
        let url = URL(fileURLWithPath: path)
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            return (.unknown, nil)
        }
        if satisfies("anchor apple", code) {
            return (.apple, nil)   // OS / platform components
        }
        // Apple's first-party App Store apps (Logic Pro, Xcode, …) use this leaf cert.
        // There is no single Apple team id, so the leaf CN is the reliable marker.
        if satisfies(#"anchor apple generic and certificate leaf[subject.CN] = "Apple Mac OS Application Signing""#, code) {
            return (.apple, nil)
        }
        if satisfies("anchor apple generic", code) {
            return (.thirdParty, teamID(forCode: code))
        }
        return (.unknown, nil)
    }

    private static func satisfies(_ requirement: String, _ code: SecStaticCode) -> Bool {
        var req: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &req) == errSecSuccess,
              let req else { return false }
        return SecStaticCodeCheckValidity(code, [], req) == errSecSuccess
    }

    private static func teamID(forCode code: SecStaticCode) -> String? {
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Pull the team id out of `certificate leaf[subject.OU] = "TEAMID"`.
    private static func teamID(in requirement: String) -> String? {
        guard let range = requirement.range(of: #"subject\.OU\]?\s*=\s*"([^"]+)""#,
                                            options: .regularExpression) else { return nil }
        let match = String(requirement[range])
        guard let q1 = match.firstIndex(of: "\""),
              let q2 = match.lastIndex(of: "\""), q1 != q2 else { return nil }
        return String(match[match.index(after: q1)..<q2])
    }
}
