import Foundation

/// Shared identifiers for Share Extension, Shortcuts, and the Beaver app.
public enum BeaverIntegration: Sendable {
    public static let appGroupID = "group.com.eldartutnjic.PDFHub"
    public static let urlScheme = "beaver"
    public static let importURL = URL(string: "beaver://import")!
    public static let scanURL = URL(string: "beaver://scan")!
    public static let inboxFolderName = "Inbox"
    public static let maxInputs = 16
    public static let maxPages = 200
    public static let maxFileBytes = 100 * 1024 * 1024
    public static let maxTotalBytes = 200 * 1024 * 1024
}
