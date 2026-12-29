// macOS: swiftc Stride/Models/ActivityModels.swift Stride/Models/EngagementModels.swift Stride/Models/AdventureModels.swift Stride/Models/AdventureArchiveData.swift Tests/AdventureArchiveChecks.swift -o /tmp/stride-adventure-archive && /tmp/stride-adventure-archive
import Foundation
import CoreLocation

@main
struct AdventureArchiveChecks {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(120)
        let points = [28.101, 28.101, 28.105].map {
            RoutePoint(location: CLLocation(coordinate: CLLocationCoordinate2D(latitude: $0, longitude: 77.101),
                                            altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: start))
        }
        let workout = Workout(startedAt: start, endedAt: end, duration: 120, steps: 200, distanceMeters: 600,
                              segments: [RouteSegment(points: points)])
        let deleted = Workout(startedAt: start, endedAt: end, duration: 120, steps: 100, distanceMeters: 300,
                              segments: [RouteSegment(points: points)])
        let invalid = Workout(startedAt: start, endedAt: end, duration: 0, steps: nil, distanceMeters: 200,
                              segments: [RouteSegment(points: points)])
        let data = AdventureArchiveData.build(workouts: [workout, workout, deleted, invalid], deleted: [deleted.id], now: end)
        precondition(data.activities.count == 1 && data.activities[0].id == workout.id)
        precondition(data.activities[0].cells.count == 2)
        precondition(Set(data.coverage.map(\.id)) == data.activities[0].cells)
        precondition(data.coverage.allSatisfy { $0.sessions == 1 })
        let noGPS = Workout(startedAt: start, endedAt: end, duration: 60, steps: 2, distanceMeters: 0, segments: [])
        let emptyGPS = AdventureArchiveData.build(workouts: [noGPS], deleted: [], now: end)
        precondition(emptyGPS.coverage.isEmpty && emptyGPS.activities.count == 1)
        print("PASS: real Workout/RoutePoint adapter, repeat fixes, deletion, duplicate workout IDs and missing GPS")
    }
}
