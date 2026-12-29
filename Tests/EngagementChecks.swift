// Run on macOS: swiftc Stride/Models/ActivityModels.swift Stride/Models/EngagementModels.swift Tests/EngagementChecks.swift -o /tmp/stride-engagement && /tmp/stride-engagement
import Foundation
import CoreLocation

@main
struct EngagementChecks {
    static func main() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-29T12:00:00Z")!
        let today = utc.startOfDay(for: now)
        let yesterday = utc.date(byAdding: .day, value: -1, to: today)!
        let before = utc.date(byAdding: .day, value: -2, to: today)!
        let archive = ActivityArchive(days: [
            DailyArchiveEntry(deviceID: UUID(), date: before, steps: 10000, distanceMeters: nil, floors: nil, observedAt: now),
            DailyArchiveEntry(deviceID: UUID(), date: yesterday, steps: 9000, distanceMeters: nil, floors: nil, observedAt: now),
            DailyArchiveEntry(deviceID: UUID(), date: yesterday, steps: 10000, distanceMeters: nil, floors: nil, observedAt: now)
        ])
        let days = Engagement.dailySteps(archive, todaySteps: 500, now: now, calendar: utc)
        precondition(days[yesterday] == 10000, "Never sum overlapping device steps")
        let streak = Engagement.streaks(days, goal: 8000, now: now, calendar: utc)
        precondition(streak.current == 2 && streak.longest == 2, "Incomplete today should not break streak")
        let date = ISO8601DateFormatter().date(from: "2026-12-28T01:00:00Z")!
        let india = TimeZone(secondsFromGMT: 19800)!
        var local = utc; local.timeZone = india
        precondition(Engagement.sharedWeekSteps([local.startOfDay(for: date): 8000], now: now, timeZone: india) == 8000)
        let location = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 28.1, longitude: 77.1), altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: date)
        let point = RoutePoint(location: location)
        let route = RouteSegment(points: [point, point, point])
        let one = Workout(startedAt: date, endedAt: date.addingTimeInterval(60), duration: 60, steps: 100, distanceMeters: 100, segments: [route])
        let two = Workout(startedAt: date, endedAt: date.addingTimeInterval(60), duration: 60, steps: 100, distanceMeters: 100, segments: [route])
        let visits = Engagement.coverage([one, two])
        precondition(visits.count == 1 && visits[0].sessions == 2, "Repeat points must not inflate visit count")
        precondition(ExploreCell(latitude: .nan, longitude: 0) == nil)
        print("PASS: engagement coverage, daily merge, streak and UTC week checks")
    }
}
