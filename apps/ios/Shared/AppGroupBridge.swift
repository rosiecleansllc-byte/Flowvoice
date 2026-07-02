#if os(iOS)
import Foundation

/// Passes dictation results from the containing app to the keyboard extension
/// through an App Group shared container — the only sanctioned channel, since
/// the keyboard cannot record audio or (by default) use the network.
///
/// The app WRITES; the keyboard READS. Add the same App Group id to both
/// targets' entitlements.
public struct AppGroupBridge {

    public struct Payload: Codable, Sendable {
        public let cleanedText: String
        public let rawText: String
        public let createdAt: Date
        public init(cleanedText: String, rawText: String, createdAt: Date = Date()) {
            self.cleanedText = cleanedText
            self.rawText = rawText
            self.createdAt = createdAt
        }
    }

    private let defaults: UserDefaults?
    private let key = "flowvoice.latestResult"

    /// - Parameter appGroup: e.g. "group.com.yourorg.flowvoice"
    public init(appGroup: String) {
        self.defaults = UserDefaults(suiteName: appGroup)
    }

    /// Called by the containing app after transcription + cleanup.
    public func write(cleanedText: String, rawText: String) {
        guard let defaults else { return }
        let payload = Payload(cleanedText: cleanedText, rawText: rawText)
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: key)
        }
    }

    /// Called by the keyboard extension to fetch the most recent result.
    public func readLatest() -> Payload? {
        guard let defaults, let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    /// Clear after inserting so the same text isn't inserted twice.
    public func clear() {
        defaults?.removeObject(forKey: key)
    }
}
#endif
