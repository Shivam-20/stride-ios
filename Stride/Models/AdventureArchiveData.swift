import Foundation

struct AdventureArchiveData {
    let activities: [AdventureActivity]
    let coverage: [ExploreVisit]

    /// Derive all areas from actual recorded fixes, never from inferred paths.
    static func build(workouts: [Workout], deleted: Set<UUID>, now: Date = Date()) -> AdventureArchiveData {
        var eligible: [AdventureActivity] = []
        var records: [Workout] = []
        var seen = Set<UUID>()
        for workout in workouts where !deleted.contains(workout.id) && !seen.contains(workout.id) {
            var cells = Set<String>()
            for point in workout.segments.lazy.flatMap(\.points) {
                guard point.timestamp.timeIntervalSinceReferenceDate.isFinite,
                      let cell = ExploreCell(latitude: point.latitude, longitude: point.longitude) else { continue }
                cells.insert(cell.id)
            }
            let activity = AdventureActivity(id: workout.id, startedAt: workout.startedAt, endedAt: workout.endedAt,
                                             duration: workout.duration, distanceMeters: workout.distanceMeters,
                                             steps: workout.steps, isWalk: workout.activityKind == .walk, cells: cells)
            guard !AdventureRules.eligibleActivities([activity], now: now).isEmpty else { continue }
            seen.insert(workout.id)
            eligible.append(activity)
            records.append(workout)
        }
        return AdventureArchiveData(activities: eligible, coverage: Engagement.coverage(records))
    }
}
