import Foundation
import SwiftUI

@MainActor
final class WorkoutStore: ObservableObject {
    @Published private(set) var archive = ActivityArchive()
    @Published private(set) var error: String?
    @Published private(set) var revision = 0
    @Published private(set) var workoutRevision = 0
    private let fileName = "walks-v1.json"
    private var loadFailed = false
    private var deviceID: UUID {
        if let raw = UserDefaults.standard.string(forKey: "stride.installationID"),
           let id = UUID(uuidString: raw) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: "stride.installationID")
        return id
    }

    init() { load() }

    var workouts: [Workout] { archive.workouts }
    private var coverageIDs: [UUID]?
    private var coverageCache: [ExploreVisit] = []
    var exploration: [ExploreVisit] {
        let ids = workouts.map(\.id)
        if coverageIDs != ids {
            coverageCache = Engagement.coverage(workouts)
            coverageIDs = ids
        }
        return coverageCache
    }
    private var adventureCache: AdventureArchiveData?
    private var adventureCacheTime = Date.distantPast
    private var adventureNextRefresh: Date?
    var adventureData: AdventureArchiveData {
        let now = Date()
        if let cached = adventureCache, now >= adventureCacheTime,
           adventureNextRefresh.map({ now < $0 }) ?? true { return cached }
        let built = AdventureArchiveData.build(workouts: workouts, deleted: archive.deletedWorkoutIDs, now: now)
        adventureCache = built
        adventureCacheTime = now
        adventureNextRefresh = workouts.lazy.map(\.endedAt).filter { $0.timeIntervalSinceReferenceDate.isFinite && $0 > now }.min()
        return built
    }
    var canSync: Bool { !loadFailed }

    private func fileURL() throws -> URL {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("Stride", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Prevent iCloud device backup from copying the offline archive.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedDirectory = directory
        try protectedDirectory.setResourceValues(values)
        return directory.appendingPathComponent(fileName)
    }

    private func load() {
        do {
            let url = try fileURL()
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            let data = try Data(contentsOf: url)
            // Migrate version 1.x's array without destroying the original on error.
            if let stored = try? JSONDecoder().decode(ActivityArchive.self, from: data) {
                archive = stored.merged(with: ActivityArchive())
            } else {
                let old = try JSONDecoder().decode([Workout].self, from: data)
                archive = ActivityArchive(workouts: old.sorted { $0.startedAt > $1.startedAt })
            }
        } catch {
            loadFailed = true
            self.error = "Your saved history could not be opened. Existing data will not be overwritten."
        }
    }

    @discardableResult
    private func persist(_ value: ActivityArchive, change: Bool = true, workoutsChanged: Bool = false) -> Bool {
        guard !loadFailed else { return false }
        do {
            try JSONEncoder().encode(value).write(to: fileURL(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if workoutsChanged {
                coverageIDs = nil
                adventureCache = nil
                workoutRevision += 1
            }
            archive = value
            error = nil
            if change { revision += 1 }
            return true
        } catch {
            self.error = "Activity data could not be saved. Please try again."
            return false
        }
    }

    @discardableResult
    func add(_ workout: Workout) -> Bool {
        guard !archive.deletedWorkoutIDs.contains(workout.id) else { return false }
        var updated = archive
        updated.workouts = ([workout] + workouts.filter { $0.id != workout.id }).sorted { $0.startedAt > $1.startedAt }
        return persist(updated, workoutsChanged: true)
    }

    func contains(_ id: UUID) -> Bool { workouts.contains { $0.id == id } }

    func delete(_ workout: Workout) {
        var updated = archive
        updated.workouts.removeAll { $0.id == workout.id }
        updated.deletedWorkoutIDs.insert(workout.id)
        _ = persist(updated, workoutsChanged: true)
    }

    func retrySave() { _ = persist(archive, change: false) }

    var today: [Workout] { workouts.filter { Calendar.current.isDateInToday($0.startedAt) } }

    func recordDaily(date: Date, steps: Int, distanceMeters: Double?, floors: Int?) {
        let entry = DailyArchiveEntry(deviceID: deviceID, date: date, steps: steps,
                                      distanceMeters: distanceMeters, floors: floors, observedAt: Date())
        if let previous = archive.days.first(where: { $0.id == entry.id }) {
            if previous.steps == steps && previous.distanceMeters == distanceMeters && previous.floors == floors { return }
            // Keep writes bounded during frequent sensor callbacks.
            if Calendar.current.isDateInToday(date), Date().timeIntervalSince(previous.observedAt) < 60 { return }
        }
        var updated = archive
        updated.days.removeAll { $0.id == entry.id }
        updated.days.append(entry)
        updated.days.sort { $0.date > $1.date }
        _ = persist(updated)
    }

    /// Merge current local changes even if a network request was in flight.
    /// Applying a cloud snapshot does not itself trigger another upload.
    @discardableResult
    func applyCloudArchive(_ remote: ActivityArchive) -> Bool {
        persist(archive.merged(with: remote), change: false, workoutsChanged: true)
    }
}
