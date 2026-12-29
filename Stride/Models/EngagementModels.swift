import Foundation
import CoreLocation

/// Coverage of recorded GPS fixes, not claims about ownership or visited streets.
/// Cells are 0.002° by 0.002°; physical width varies with latitude.
struct ExploreCell: Identifiable, Hashable {
    static let size = 0.002
    let row: Int
    let column: Int
    var id: String { "\(row):\(column)" }

    init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite, (-90.0..<90.0).contains(latitude),
              (-180.0..<180.0).contains(longitude) else { return nil }
        row = Int(floor((latitude + 90) / Self.size))
        column = Int(floor((longitude + 180) / Self.size))
    }

    var corners: [CLLocationCoordinate2D] {
        let south = Double(row) * Self.size - 90
        let west = Double(column) * Self.size - 180
        return [
            .init(latitude: south, longitude: west),
            .init(latitude: south + Self.size, longitude: west),
            .init(latitude: south + Self.size, longitude: west + Self.size),
            .init(latitude: south, longitude: west + Self.size)
        ]
    }
}

struct ExploreVisit: Identifiable {
    let cell: ExploreCell
    var firstSeen: Date
    var lastSeen: Date
    var sessions: Int
    var id: String { cell.id }
}

enum Engagement {
    /// Repeated fixes within one workout count as one visit to a given cell.
    static func coverage(_ workouts: [Workout]) -> [ExploreVisit] {
        var result: [ExploreCell: ExploreVisit] = [:]
        for workout in workouts {
            var visited: [ExploreCell: (Date, Date)] = [:]
            for point in workout.segments.lazy.flatMap(\.points) {
                guard point.timestamp.timeIntervalSinceReferenceDate.isFinite,
                      let cell = ExploreCell(latitude: point.latitude, longitude: point.longitude) else { continue }
                if let dates = visited[cell] {
                    visited[cell] = (min(dates.0, point.timestamp), max(dates.1, point.timestamp))
                } else {
                    visited[cell] = (point.timestamp, point.timestamp)
                }
            }
            for (cell, dates) in visited {
                if var prior = result[cell] {
                    prior.firstSeen = min(prior.firstSeen, dates.0)
                    prior.lastSeen = max(prior.lastSeen, dates.1)
                    prior.sessions += 1
                    result[cell] = prior
                } else {
                    result[cell] = ExploreVisit(cell: cell, firstSeen: dates.0, lastSeen: dates.1, sessions: 1)
                }
            }
        }
        return result.values.sorted {
            $0.lastSeen == $1.lastSeen ? $0.id < $1.id : $0.lastSeen > $1.lastSeen
        }
    }

    /// Use the highest single-device daily reading, never sum overlapping devices.
    static func dailySteps(_ archive: ActivityArchive, todaySteps: Int? = nil,
                           now: Date = Date(), calendar: Calendar = .current) -> [Date: Int] {
        let today = calendar.startOfDay(for: now)
        var days: [Date: Int] = [:]
        for reading in archive.days where reading.date <= now {
            let date = calendar.startOfDay(for: reading.date)
            days[date] = max(days[date] ?? 0, max(0, reading.steps))
        }
        if let todaySteps { days[today] = max(days[today] ?? 0, max(0, todaySteps)) }
        return days
    }

    /// An unfinished current day doesn't break yesterday's streak. Missing
    /// completed days don't count. Goal changes intentionally recalculate history.
    static func streaks(_ days: [Date: Int], goal: Int, now: Date = Date(),
                        calendar: Calendar = .current, recoveryDays: Set<Date> = []) -> (current: Int, longest: Int) {
        let threshold = max(1, goal)
        let today = calendar.startOfDay(for: now)
        let qualified = Set(days.filter { $0.key <= today && $0.value >= threshold }.map(\.key))
        let rests = Set(recoveryDays.filter { $0 <= now && $0.timeIntervalSinceReferenceDate.isFinite }
            .map { calendar.startOfDay(for: $0) }).subtracting(qualified)
        let covered = qualified.union(rests)
        guard !qualified.isEmpty else { return (0, 0) }
        var day = covered.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        var current = 0
        while covered.contains(day) {
            if qualified.contains(day) { current += 1 }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day), previous < day else { break }
            day = previous
        }
        var longest = 0
        var run = 0
        var previous: Date?
        for date in covered.sorted() {
            if previous.flatMap({ calendar.date(byAdding: .day, value: 1, to: $0) }) != date { run = 0 }
            if qualified.contains(date) { run += 1 }
            longest = max(longest, run)
            previous = date
        }
        return (current, longest)
    }

    static func weekStart(now: Date = Date()) -> Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
    }

    /// Compare local civil-day labels to the server's Monday UTC week. A local
    /// Monday reading in a positive time zone isn't accidentally assigned to Sunday.
    static func sharedWeekSteps(_ days: [Date: Int], now: Date = Date(), timeZone: TimeZone = .current) -> Int {
        let start = weekStart(now: now)
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = utc.startOfDay(for: now)
        return days.reduce(0) { total, entry in
            let label = local.dateComponents([.year, .month, .day], from: entry.key)
            guard let day = utc.date(from: label), day >= start, day <= end else { return total }
            return min(1_000_000, total + min(max(0, entry.value), 1_000_000))
        }
    }

    struct Badge: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let requirement: String
        let earned: Bool
    }

    static func badges(workouts: [Workout], cells: Int, longest: Int, maxSteps: Int) -> [Badge] {
        [
            Badge(id: "first", name: "First steps", symbol: "figure.walk", requirement: "Record an activity", earned: !workouts.isEmpty),
            Badge(id: "streak", name: "7-day fire", symbol: "flame.fill", requirement: "Reach your goal 7 days in a row", earned: longest >= 7),
            Badge(id: "explore", name: "Explorer", symbol: "map.fill", requirement: "Record GPS fixes in 10 cells", earned: cells >= 10),
            Badge(id: "10k", name: "10K day", symbol: "medal.fill", requirement: "Record a 10,000-step day", earned: maxSteps >= 10_000),
            Badge(id: "5k", name: "First 5K", symbol: "flag.checkered", requirement: "Record a 5 km activity", earned: workouts.contains { $0.distanceMeters >= 5_000 }),
            Badge(id: "ten", name: "Keep moving", symbol: "trophy.fill", requirement: "Record 10 activities", earned: workouts.count >= 10)
        ]
    }
}
