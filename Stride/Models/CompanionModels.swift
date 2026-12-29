import Foundation
#if os(iOS)
import ActivityKit
#endif

struct WidgetSnapshot: Codable, Equatable {
    let date: Date
    let savedAt: Date
    let steps: Int?
    let goal: Int
    let streak: Int
    let cells: Int
}

/// Minimal local aggregate file; never contains coordinates, account IDs or tokens.
/// The App Group directory is excluded from backup before writing.
enum WidgetSnapshotFile {
    private static func url() -> URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StrideAppGroupIdentifier") as? String,
              group.hasPrefix("group."), !group.contains("$("),
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
                .appendingPathComponent("StrideWidget", isDirectory: true) else { return nil }
        return directory.appendingPathComponent("snapshot.json")
    }
    static func load() -> WidgetSnapshot? {
        guard let url = url(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
    static func save(_ snapshot: WidgetSnapshot) throws {
        guard let url = url() else { throw CocoaError(.fileNoSuchFile) }
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func clear() throws {
        if let url = url(), FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

#if os(iOS)
struct StrideLiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: String
        let elapsed: Double
        let timerAnchor: Date?
        let distanceMeters: Double
        let steps: Int?
    }
    let workID: UUID
    let activityName: String
}
#endif
