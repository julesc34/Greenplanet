import Foundation

/// Where the app and the widget share their files.
public enum SharedContainer {
    /// Info.plist key holding the App Group identifier (set from the `EXIST_APP_GROUP`
    /// build setting in project.yml, so it is defined in a single place).
    public static let infoPlistKey = "EXISTAppGroup"
    public static let fallbackGroupID = "group.com.example.exist"
    static let folderName = "Constellation"

    public static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: infoPlistKey) as? String) ?? fallbackGroupID
    }

    /// True when the App Group is available (it must be for the widget to see anything).
    public static var isShared: Bool {
        #if canImport(Darwin)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
        #else
        return false
        #endif
    }

    /// The shared directory, or the app's private Application Support as a fallback
    /// (the app then still works, but the widget cannot see the constellation).
    public static func directory() -> URL {
        #if canImport(Darwin)
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return group.appendingPathComponent(folderName, isDirectory: true)
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent(folderName, isDirectory: true)
    }
}
