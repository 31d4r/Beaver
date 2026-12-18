import BeaverCore
import Foundation

enum CompressionPreference {
    static let key = "baceCompressionMode"

    static var mode: CompressionMode {
        get {
            let raw = UserDefaults.standard.string(forKey: key) ?? CompressionMode.adaptive.rawValue
            return CompressionMode(rawValue: raw) ?? .adaptive
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}
