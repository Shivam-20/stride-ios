import Foundation
import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

/// Protected, backup-excluded local preferences and one compressed photo per
/// retained workout. Never serialized into ActivityArchive or cloud requests.
@MainActor
final class LifeStore: ObservableObject {
    @Published private(set) var state = LifeState()
    @Published private(set) var photoIDs: Set<UUID> = []
    @Published private(set) var error: String?
    @Published private(set) var unavailable = false
    private let fileName = "life-v1.json"
    private let limit = 2 * 1024 * 1024

    init() {
        do {
            let url = try directory().appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                guard let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes <= limit else { throw LifeError.invalid }
                let saved = try JSONDecoder().decode(LifeState.self, from: Data(contentsOf: url))
                try saved.validate()
                state = saved
            }
            try refreshPhotos()
        } catch {
            unavailable = true
            self.error = LifeError.invalid.localizedDescription
        }
    }

    private func directory() throws -> URL {
        var url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appendingPathComponent("Stride", isDirectory: true).appendingPathComponent("Life", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
        return url
    }

    private func edit(_ change: (inout LifeState) throws -> Void) {
        guard !unavailable else { return }
        do {
            var copy = state
            try change(&copy)
            try copy.validate()
            let data = try JSONEncoder().encode(copy)
            guard data.count <= limit else { throw LifeError.invalid }
            try data.write(to: directory().appendingPathComponent(fileName),
                           options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            state = copy
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func setSeason(_ season: LifeSeason) { edit { $0.season = season } }
    func toggleRecovery(now: Date = Date()) { edit { try $0.toggleRecovery(now: now) } }
    func join(activities: [AdventureActivity], adaptive: Bool, now: Date = Date()) { edit { $0.join(now: now, adaptive: adaptive, activities: activities) } }
    func leaveChallenge() { edit { $0.leaveChallenge() } }
    func saveRoute(_ id: UUID?) { edit { $0.savedRouteID = id } }

    private func photoURL(_ id: UUID) throws -> URL {
        try directory().appendingPathComponent(id.uuidString).appendingPathExtension("jpg")
    }

    private func refreshPhotos() throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: nil)
        photoIDs = Set(files.filter { $0.pathExtension == "jpg" }.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }

    func photo(_ id: UUID) -> UIImage? {
        guard photoIDs.contains(id), let url = try? photoURL(id) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    func attachPhoto(_ data: Data, id: UUID, retainedIDs: Set<UUID>) throws {
        guard !unavailable, retainedIDs.contains(id) else { throw LifeError.missingActivity }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ]
        guard data.count <= 25 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw LifeError.photoTooLarge }
        // Re-encode pixel data, not original EXIF or precise photo location.
        guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.8), jpeg.count <= limit else { throw LifeError.photoTooLarge }
        try jpeg.write(to: photoURL(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        photoIDs.insert(id)
    }

    func removePhoto(_ id: UUID) {
        do {
            let url = try photoURL(id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            photoIDs.remove(id)
        } catch { self.error = "Could not remove the local photo. Try again." }
    }

    /// If the archive failed to open do not infer that every activity was deleted.
    func reconcile(retainedIDs: Set<UUID>, archiveAvailable: Bool) {
        guard archiveAvailable else { return }
        for id in photoIDs.subtracting(retainedIDs) { removePhoto(id) }
        if let id = state.savedRouteID, !retainedIDs.contains(id) { saveRoute(nil) }
    }
    func clearError() { if !unavailable { error = nil } }
}
