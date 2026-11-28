import Foundation

/// Background classifier: decides Origin + final Presence per client without touching AppKit,
/// so it can run off the main thread (LOGIC §4, §5).
enum SignatureClassifier {

    struct Input {
        let client: String
        let clientType: Int
        let csreq: Data?
        let path: String?      // located by AppResolver (app bundle / existing path)
        let fastPresent: Bool  // already found via LaunchServices / launchd / running process
    }

    struct Output {
        let origin: AppOrigin
        let teamID: String?
        let presence: AppPresence
        let spotlightPath: String?
    }

    static func classify(_ inputs: [Input]) -> [String: Output] {
        var result: [String: Output] = [:]
        result.reserveCapacity(inputs.count)

        for input in inputs {
            var present = input.fastPresent
            var path = input.path
            var spotlightPath: String?

            // Spotlight as a final presence signal for on-demand extensions/XPC.
            if !present, input.clientType == 0, let found = Spotlight.path(forBundleID: input.client) {
                present = true
                path = path ?? found
                spotlightPath = found
            }

            // Origin: prefer the live binary signature — it's accurate and recognizes Apple's
            // first-party App Store apps (Logic Pro, Xcode). Fall back to the csreq TCC recorded,
            // which still works for orphaned grants that have no binary on disk.
            var origin = AppOrigin.unknown
            var team: String?
            if let path {
                (origin, team) = CodeSignature.classify(binaryPath: path)
            }
            if origin == .unknown {
                (origin, team) = CodeSignature.classify(csreq: input.csreq)
            }

            result[input.client] = Output(
                origin: origin,
                teamID: team,
                presence: present ? .found : .notFound,
                spotlightPath: spotlightPath
            )
        }
        return result
    }
}
