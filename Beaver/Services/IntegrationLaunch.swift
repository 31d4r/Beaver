import Foundation

/// Flags set by Shortcuts or the `beaver://` URL scheme before the mobile UI appears.
enum IntegrationLaunch {
    @MainActor static var openScan = false

    @MainActor
    static func consumeOpenScan() -> Bool {
        let value = openScan
        openScan = false
        return value
    }
}
