import Foundation
import CoreLocation

struct LifeRoute: Identifiable {
    let workout: Workout
    let distanceFromLastFix: Double
    var id: UUID { workout.id }
}

enum LifeArchiveData {
    static func retained(_ workouts: [Workout], activities: [AdventureActivity]) -> [Workout] {
        let eligible = Dictionary(activities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        return workouts.filter { workout in
            guard let activity = eligible[workout.id], activity.startedAt == workout.startedAt,
                  activity.endedAt == workout.endedAt, activity.duration == workout.duration,
                  activity.distanceMeters == workout.distanceMeters else { return false }
            return seen.insert(workout.id).inserted
        }
            .sorted { $0.startedAt > $1.startedAt }
    }

    private static func validFixes(_ workout: Workout) -> [RoutePoint] {
        workout.segments.flatMap(\.points).filter {
            $0.timestamp >= workout.startedAt && $0.timestamp <= workout.endedAt &&
            ExploreCell(latitude: $0.latitude, longitude: $0.longitude) != nil
        }
    }

    /// Offline replay suggestions, ranked from the last saved GPS fix, never live
    /// location or generated turn-by-turn navigation. No external map requests.
    static func suggestedRoutes(_ workouts: [Workout], limit: Int = 5) -> [LifeRoute] {
        guard let anchor = workouts.lazy.compactMap({ validFixes($0).last }).first else { return [] }
        return Array(workouts.compactMap { workout -> LifeRoute? in
            let fixes = validFixes(workout)
            guard workout.activityKind == .walk, workout.distanceMeters > 0,
                  fixes.count >= 2, let start = fixes.first else { return nil }
            let distance = start.location.distance(from: anchor.location)
            guard distance.isFinite, distance <= 5000 else { return nil }
            return LifeRoute(workout: workout, distanceFromLastFix: distance)
        }.sorted {
            $0.distanceFromLastFix == $1.distanceFromLastFix ? $0.id.uuidString < $1.id.uuidString :
                $0.distanceFromLastFix < $1.distanceFromLastFix
        }.prefix(max(0, limit)))
    }
}
