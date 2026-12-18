import Foundation

public enum CompressionError: Error, Equatable, Sendable {
    case cancelled
    case invalidInput
    case encodingFailed
    case tooLarge
}
