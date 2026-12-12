import Foundation

public struct VaultSnapshot: Codable, Sendable {
    public var schemaVersion: Int
    public var collections: [CollectionItem]
    public var items: [SavedItem]

    public init(schemaVersion: Int = 1, collections: [CollectionItem] = [], items: [SavedItem] = []) {
        self.schemaVersion = schemaVersion
        self.collections = collections
        self.items = items
    }
}

/// Atomic file-coordinated JSON store shared inside App Group (`group.ir.khs.save`)
/// between the Main App and iOS Share Extension (and reusable on macOS).
public actor KhsLocalStore {
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private let decoder = JSONDecoder()

    public init() {}

    public func load() -> VaultSnapshot {
        let url = AppGroupContainer.vaultFileURL()
        var snapshot = VaultSnapshot()
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            if let data = try? Data(contentsOf: readURL),
               let decoded = try? decoder.decode(VaultSnapshot.self, from: data) {
                snapshot = decoded
            }
        }
        return snapshot
    }

    public func save(_ snapshot: VaultSnapshot) {
        let url = AppGroupContainer.vaultFileURL()
        let parent = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        guard let data = try? encoder.encode(snapshot) else { return }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { writeURL in
            try? data.write(to: writeURL, options: .atomic)
        }
    }

    public func mutate<T: Sendable>(_ transform: (inout VaultSnapshot) -> T) -> (T, VaultSnapshot) {
        var current = load()
        let result = transform(&current)
        save(current)
        return (result, current)
    }
}
