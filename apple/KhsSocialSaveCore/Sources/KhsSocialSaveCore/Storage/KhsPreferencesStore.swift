import Foundation

/// Persists `UserPreferences` in the shared App Group `UserDefaults` so both Main App and Share Extension
/// read the exact same theme, active YouTube quality, auto-download mode, and last used collection.
public final class KhsPreferencesStore: Sendable {
    private static let key = "khs_user_preferences_v1"

    public init() {}

    public func load() -> UserPreferences {
        let defaults = AppGroupContainer.sharedUserDefaults()
        guard let data = defaults.data(forKey: Self.key),
              let prefs = try? JSONDecoder().decode(UserPreferences.self, from: data) else {
            return UserPreferences()
        }
        return prefs
    }

    public func save(_ prefs: UserPreferences) {
        let defaults = AppGroupContainer.sharedUserDefaults()
        if let data = try? JSONEncoder().encode(prefs) {
            defaults.set(data, forKey: Self.key)
            defaults.synchronize()
        }
    }

    @discardableResult
    public func update(_ mutate: (inout UserPreferences) -> Void) -> UserPreferences {
        var current = load()
        mutate(&current)
        if current.syncServerUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current.syncServerUrl = UserPreferences.defaultSyncServerUrl
        }
        save(current)
        return current
    }
}
