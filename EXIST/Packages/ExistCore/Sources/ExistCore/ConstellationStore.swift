import Foundation

/// Persists the constellation in a directory (the shared App Group container on iOS).
///
/// Files:
/// - `constellation.json`         the full, append-only constellation (source of truth)
/// - `constellation.backup.json`  the previous version, used if the main file is unreadable
/// - `widget_snapshot.json`       the light version read by the widget
///
/// A constellation is precious: an unreadable file is never overwritten, it is moved
/// aside (`constellation.unreadable-<timestamp>.json`) before anything else is written.
public actor ConstellationStore {
    public static let mainFileName = "constellation.json"
    public static let backupFileName = "constellation.backup.json"
    public static let snapshotFileName = "widget_snapshot.json"

    public nonisolated let directory: URL
    private var cache: Constellation?

    public init(directory: URL) {
        self.directory = directory
    }

    private var mainURL: URL { directory.appendingPathComponent(Self.mainFileName) }
    private var backupURL: URL { directory.appendingPathComponent(Self.backupFileName) }
    private var snapshotURL: URL { directory.appendingPathComponent(Self.snapshotFileName) }

    // MARK: Reading

    /// Loads the constellation (empty if none yet). Falls back to the backup if needed.
    public func load() throws -> Constellation {
        if let cache { return cache }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        guard manager.fileExists(atPath: mainURL.path) else {
            let empty = Constellation()
            cache = empty
            return empty
        }
        do {
            let loaded = try Self.decode(Data(contentsOf: mainURL))
            cache = loaded
            return loaded
        } catch {
            // Keep the unreadable file for a possible manual recovery.
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = directory.appendingPathComponent("constellation.unreadable-\(stamp).json")
            try? manager.moveItem(at: mainURL, to: aside)
            if let backup = try? Self.decode(Data(contentsOf: backupURL)) {
                cache = backup
                try write(backup)
                return backup
            }
            throw error
        }
    }

    // MARK: Writing

    /// Appends a particle and persists everything (constellation, backup, widget snapshot).
    @discardableResult
    public func append(_ particle: Particle) throws -> Constellation {
        var constellation = try load()
        constellation.append(particle)
        try write(constellation)
        cache = constellation
        return constellation
    }

    private func write(_ constellation: Constellation) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        // Previous version becomes the backup.
        if manager.fileExists(atPath: mainURL.path) {
            try? manager.removeItem(at: backupURL)
            try? manager.copyItem(at: mainURL, to: backupURL)
        }
        try Self.encoder.encode(constellation).write(to: mainURL, options: .atomic)

        let snapshot = WidgetSnapshot.make(from: constellation)
        try Self.encoder.encode(snapshot).write(to: snapshotURL, options: .atomic)
    }

    // MARK: Widget side (read only, no actor hop needed)

    public nonisolated static func loadSnapshot(directory: URL) -> WidgetSnapshot? {
        let url = directory.appendingPathComponent(snapshotFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    // MARK: Coding

    static func decode(_ data: Data) throws -> Constellation {
        var constellation = try decoder.decode(Constellation.self, from: data)
        constellation = migrate(constellation)
        return constellation
    }

    /// Schema migrations. Version 1 is the first one: nothing to do yet.
    static func migrate(_ constellation: Constellation) -> Constellation {
        var migrated = constellation
        if migrated.version < Constellation.currentVersion {
            migrated.version = Constellation.currentVersion
        }
        return migrated
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        // Seconds since 2001 (Date's own representation): exact round trip, so the app and
        // the widget feed bit-identical dates to the engine.
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }
}
