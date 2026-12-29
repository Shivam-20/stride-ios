import Foundation
import CoreLocation

struct RoutePoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let altitudeMeters: Double?

    init(location: CLLocation) {
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        timestamp = location.timestamp
        altitudeMeters = location.verticalAccuracy >= 0 && location.verticalAccuracy <= 15 && location.altitude.isFinite ? location.altitude : nil
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

struct RouteSegment: Codable, Identifiable {
    var id = UUID()
    var points: [RoutePoint] = []
    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }
}

enum ActivityKind: String, CaseIterable, Identifiable, Codable {
    case walk, run
    var id: String { rawValue }
    var label: String { self == .walk ? "Walk" : "Run" }
    var name: String { self == .walk ? "Walking" : "Running" }
    var icon: String { self == .walk ? "figure.walk" : "figure.run" }
}

struct DistanceSplit: Identifiable {
    let index: Int
    let meters: Double
    let seconds: TimeInterval
    let complete: Bool
    var id: Int { index }
}

struct Workout: Codable, Identifiable {
    var id = UUID()
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let steps: Int?
    let distanceMeters: Double
    let segments: [RouteSegment]
    var kind: ActivityKind? = nil

    var activityKind: ActivityKind { kind ?? .walk }
    var routePointCount: Int { segments.reduce(0) { $0 + $1.points.count } }

    var elevationGain: Double? { RouteAnalysis.elevationGain(segments) }

    var paceSecondsPerKM: Double? {
        guard distanceMeters >= 50 && duration > 0 else { return nil }
        return duration / (distanceMeters / 1000)
    }
}

struct DailyReading: Identifiable {
    let date: Date
    var steps: Int?
    var id: Date { date }
}

enum RouteAnalysis {
    /// Split elapsed time comes from adjacent GPS timestamps within each segment.
    /// Interpolate at a distance boundary; never include gaps between segments.
    static func splits(_ segments: [RouteSegment], unitMeters: Double) -> [DistanceSplit] {
        guard unitMeters.isFinite, unitMeters > 0 else { return [] }
        var result: [DistanceSplit] = []
        var pendingMeters = 0.0
        var pendingSeconds = 0.0
        for segment in segments {
            for (a, b) in zip(segment.points, segment.points.dropFirst()) {
                var meters = b.location.distance(from: a.location)
                var seconds = b.timestamp.timeIntervalSince(a.timestamp)
                guard meters.isFinite, seconds.isFinite, meters > 0, seconds > 0 else { continue }
                while meters > 0.000001 {
                    let amount = min(meters, unitMeters - pendingMeters)
                    let portion = seconds * (amount / meters)
                    pendingMeters += amount
                    pendingSeconds += portion
                    meters -= amount
                    seconds -= portion
                    if pendingMeters >= unitMeters - 0.000001 {
                        result.append(DistanceSplit(index: result.count + 1,
                                                    meters: pendingMeters, seconds: pendingSeconds, complete: true))
                        pendingMeters = 0
                        pendingSeconds = 0
                    }
                }
            }
        }
        if pendingMeters >= 1 {
            result.append(DistanceSplit(index: result.count + 1, meters: pendingMeters, seconds: pendingSeconds, complete: false))
        }
        return result
    }


    /// A conservative estimate: count sustained gains, not small GPS altitude fluctuations.
    static func elevationGain(_ segments: [RouteSegment]) -> Double? {
        var gain = 0.0
        var hasSample = false
        for segment in segments {
            var baseline: Double?
            for point in segment.points {
                guard let altitude = point.altitudeMeters else {
                    baseline = nil // don't bridge missing observations
                    continue
                }
                if let previous = baseline {
                    hasSample = true
                    let change = altitude - previous
                    if abs(change) >= 6 {
                        if change > 0 { gain += change }
                        baseline = altitude
                    }
                } else { baseline = altitude }
            }
        }
        return hasSample ? gain : nil
    }
}

enum HistoryPeriod: String, CaseIterable, Identifiable {
    case week, month, all
    var id: String { rawValue }
    var label: String {
        switch self { case .week: return "7 days"; case .month: return "30 days"; case .all: return "All time" }
    }
    func includes(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch self {
        case .week, .month:
            let days = self == .week ? 6 : 29
            let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
            return date >= start && date <= now
        case .all: return true
        }
    }
}

enum GPXExport {
    /// Contains precise route coordinates; call only after the user's explicit share action.
    static func write(_ workout: Workout) throws -> URL {
        let date = ISO8601DateFormatter()
        let locale = Locale(identifier: "en_US_POSIX")
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Stride" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><time>\(date.string(from: workout.startedAt))</time></metadata>
          <trk><name>Stride \(workout.activityKind.label.lowercased())</name>
        """
        for segment in workout.segments where !segment.points.isEmpty {
            xml += "\n<trkseg>"
            for point in segment.points {
                let lat = String(format: "%.7f", locale: locale, point.latitude)
                let lon = String(format: "%.7f", locale: locale, point.longitude)
                xml += "\n<trkpt lat=\"\(lat)\" lon=\"\(lon)\">"
                if let altitude = point.altitudeMeters {
                    xml += "<ele>\(String(format: "%.1f", locale: locale, altitude))</ele>"
                }
                xml += "<time>\(date.string(from: point.timestamp))</time></trkpt>"
            }
            xml += "\n</trkseg>"
        }
        xml += "\n</trk></gpx>\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Stride-\(UUID().uuidString).gpx")
        try Data(xml.utf8).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

enum DistanceUnit: String, CaseIterable, Identifiable {
    case kilometers, miles
    var id: String { rawValue }
    var name: String { self == .kilometers ? "Kilometers" : "Miles" }
    var short: String { self == .kilometers ? "km" : "mi" }
    var factor: Double { self == .kilometers ? 1000 : 1609.344 }

    func distance(_ meters: Double, precision: Int = 2) -> String {
        (meters / factor).formatted(.number.precision(.fractionLength(precision)))
    }

    func speed(duration: TimeInterval, meters: Double) -> String {
        guard duration >= 1 else { return "—" }
        return (meters / factor / (duration / 3600)).formatted(.number.precision(.fractionLength(1)))
    }

    var elevationUnit: String { self == .kilometers ? "m" : "ft" }

    func elevation(_ meters: Double?) -> String {
        guard let meters else { return "—" }
        let value = self == .kilometers ? meters : meters * 3.28084
        return value.formatted(.number.precision(.fractionLength(0)))
    }

    func pace(duration: TimeInterval, meters: Double) -> String {
        guard meters >= 50, duration > 0 else { return "—" }
        let seconds = Int((duration / (meters / factor)).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

enum Display {
    static func duration(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds))
        let hours = value / 3600
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, value / 60 % 60, value % 60)
        }
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    static func count(_ value: Int?) -> String {
        value.map { $0.formatted() } ?? "—"
    }
}

/// A daily sensor summary belongs to a specific installation; counts from
/// multiple iPhones must not be added together because they may overlap.
struct DailyArchiveEntry: Codable, Identifiable, Equatable {
    let deviceID: UUID
    let date: Date
    let steps: Int
    let distanceMeters: Double?
    let floors: Int?
    let observedAt: Date

    var id: String {
        "\(deviceID.uuidString)-\(date.timeIntervalSinceReferenceDate)"
    }
}

/// Local-first archive. Tombstones prevent deleted activities from being
/// resurrected when an older device joins cloud sync.
struct ActivityArchive: Codable {
    var workouts: [Workout] = []
    var deletedWorkoutIDs: Set<UUID> = []
    var days: [DailyArchiveEntry] = []

    func merged(with other: ActivityArchive) -> ActivityArchive {
        let deleted = deletedWorkoutIDs.union(other.deletedWorkoutIDs)
        var sessions: [UUID: Workout] = [:]
        for workout in other.workouts + workouts where !deleted.contains(workout.id) {
            sessions[workout.id] = workout
        }
        var readings: [String: DailyArchiveEntry] = [:]
        for entry in other.days + days {
            if let previous = readings[entry.id], previous.observedAt > entry.observedAt { continue }
            readings[entry.id] = entry
        }
        return ActivityArchive(
            workouts: sessions.values.sorted { $0.startedAt > $1.startedAt },
            deletedWorkoutIDs: deleted,
            days: readings.values.sorted { $0.date > $1.date }
        )
    }
}
