import Foundation
import SwiftUI

/// The only new persisted data is journey selection/windows and garden choices.
/// It never becomes part of ActivityArchive, a cloud request, or widget data.
@MainActor
final class AdventureStore: ObservableObject {
    @Published private(set) var state = AdventureState()
    @Published private(set) var error: String?
    @Published private(set) var unavailable = false
    private let fileName = "adventures-v1.json"
    private let sizeLimit = 2 * 1024 * 1024

    init() { load() }

    private func fileURL() throws -> URL {
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            .appendingPathComponent("Stride", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        return directory.appendingPathComponent(fileName)
    }

    private func load() {
        do {
            let url = try fileURL()
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            guard let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, count <= sizeLimit else { throw AdventureError.badState }
            let value = try JSONDecoder().decode(AdventureState.self, from: Data(contentsOf: url))
            try value.validate()
            state = value
        } catch {
            unavailable = true
            self.error = AdventureError.badState.localizedDescription
        }
    }

    private func change(_ edit: (inout AdventureState) throws -> Void) {
        guard !unavailable else { return }
        do {
            var next = state
            try edit(&next)
            try next.validate()
            let data = try JSONEncoder().encode(next)
            guard data.count <= sizeLimit else { throw AdventureError.badState }
            try data.write(to: fileURL(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            state = next
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start(_ journey: VirtualJourney, now: Date = Date()) { change { try $0.start(journey, now: now) } }
    func pause(now: Date = Date()) { change { try $0.pause(now: now) } }
    func place(_ decoration: GardenDecoration, earned: Int, plus: Bool = false) { change { try $0.place(decoration, earned: earned, plus: plus) } }
    func remove(at index: Int) { change { try $0.remove(at: index) } }
    func clearError() { if !unavailable { error = nil } }
}
