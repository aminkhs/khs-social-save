import Foundation

/// Resolves the shared App Group container (`group.ir.khs.save`) used by the Main App and Share Extension,
/// falling back cleanly to Application Support during local unit tests or unsigned dev runs.
public enum AppGroupContainer {
    public static let appGroupIdentifier = "group.ir.khs.save"
    public static let darwinSyncNotification = "ir.khs.save.vaultDidChange"

    /// Override root directory in unit tests.
    nonisolated(unsafe) public static var testOverrideDirectory: URL?

    public static func baseDirectory() -> URL {
        if let override = testOverrideDirectory {
            try? FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
            return override
        }
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            let dir = shared.appendingPathComponent("KhsSocialSave", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("KhsSocialSave", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func vaultFileURL() -> URL {
        baseDirectory().appendingPathComponent("khs_vault.json")
    }

    public static func offlineMediaDirectory() -> URL {
        let dir = baseDirectory().appendingPathComponent("offline_media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func thumbnailsDirectory() -> URL {
        let dir = baseDirectory().appendingPathComponent("thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func resolveFileURL(relativePath: String) -> URL {
        if relativePath.hasPrefix("/") {
            return URL(fileURLWithPath: relativePath)
        }
        return baseDirectory().appendingPathComponent(relativePath)
    }

    public static func sharedUserDefaults() -> UserDefaults {
        if let testOverride = testOverrideDirectory {
            let suite = "khs.test.\(testOverride.lastPathComponent)"
            return UserDefaults(suiteName: suite) ?? .standard
        }
        return UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }
}
