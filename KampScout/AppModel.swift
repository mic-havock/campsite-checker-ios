import Foundation
import KampScoutKit
import Observation

/// Stores the API root and builds a client when the address is valid.
@MainActor
@Observable
final class AppModel {
    var baseURLString: String {
        didSet {
            let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed, forKey: Self.storageKey)
        }
    }

    var client: KampScoutClient? {
        guard let url = KampScoutClient.makeBaseURL(from: baseURLString) else {
            return nil
        }
        return KampScoutClient(baseURL: url)
    }

    var baseURLMessage: String {
        if client != nil {
            return "Campground search uses this Kamp Scout API."
        }
        return KampScoutError.invalidURL.userMessage
    }

    static let storageKey = "kampScout.apiBaseURL"
    static let defaultBaseURLString = "https://api.kampscout.com/api"

    init(defaults: UserDefaults = .standard) {
        let stored = defaults.string(forKey: Self.storageKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        baseURLString = stored.isEmpty ? Self.defaultBaseURLString : stored
    }
}
