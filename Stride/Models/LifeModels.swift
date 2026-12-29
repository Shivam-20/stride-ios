import Foundation

enum LifeSeason: String, CaseIterable, Codable, Identifiable {
    case spring, summer, autumn, winter
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum LifeError: LocalizedError {
    case invalid, recoveryLimit, photoTooLarge, missingActivity
    var errorDescription: String? {
        switch self {
        case .invalid: return "Life preferences are unavailable. Existing data was not overwritten."
        case .recoveryLimit: return "One recovery day is available in a rolling seven-day period."
        case .photoTooLarge: return "Choose a supported image smaller than 25 MB."
        case .missingActivity: return "This activity is no longer in your saved history."
        }
    }
}

/// Local UI choices only. No activity duplication or cloud credentials.
struct LifeState: Codable {
    var schemaVersion = 1
    var season: LifeSeason = .spring
    private(set) var recoveryDays: Set<Date> = []
    private(set) var challenge: LifeChallenge?
    var savedRouteID: UUID?

    func validate() throws {
        guard schemaVersion == 1, recoveryDays.count <= 4096,
              recoveryDays.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }),
              challenge.map({ $0.joinedAt.timeIntervalSinceReferenceDate.isFinite && (1...30).contains($0.minutes) }) ?? true
        else { throw LifeError.invalid }
    }

    mutating func toggleRecovery(now: Date, calendar: Calendar = .current) throws {
        try validate()
        let today = calendar.startOfDay(for: now)
        if let existing = recoveryDays.first(where: { calendar.isDate($0, inSameDayAs: today) }) {
            recoveryDays.remove(existing); return
        }
        guard let start = calendar.date(byAdding: .day, value: -6, to: today),
              recoveryDays.count < 4096,
              !recoveryDays.contains(where: { $0 >= start }) else { throw LifeError.recoveryLimit }
        recoveryDays.insert(today)
    }

    mutating func join(now: Date, adaptive: Bool, activities: [AdventureActivity], calendar: Calendar = .current) {
        challenge = LifeChallenge(joinedAt: now, adaptive: adaptive,
                                  minutes: adaptive ? LifeRules.suggestedMinutes(activities, now: now, calendar: calendar) : 1)
    }
    mutating func leaveChallenge() { challenge = nil }
}

struct LifeChallenge: Codable, Equatable {
    let joinedAt: Date
    let adaptive: Bool
    let minutes: Int
    func isCurrent(now: Date, calendar: Calendar = .current) -> Bool {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return false }
        return joinedAt >= week.start && joinedAt <= now
    }
    func progress(_ activities: [AdventureActivity], now: Date, calendar: Calendar = .current) -> Int {
        guard isCurrent(now: now, calendar: calendar) else { return 0 }
        let eligible = AdventureRules.eligibleActivities(activities, now: now).filter {
            $0.isWalk && $0.startedAt >= joinedAt
        }
        if !adaptive { return min(3, eligible.count) }
        let days = Dictionary(grouping: eligible, by: { calendar.startOfDay(for: $0.startedAt) })
        return min(3, days.values.filter { $0.reduce(0) { $0 + $1.duration } >= Double(minutes * 60) }.count)
    }
}

struct LifeRecap {
    let count: Int
    let distanceMeters: Double
    let seconds: TimeInterval
    let areas: Int
    let longest: Double?
}

struct LifeBadge: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let requirement: String
    let earned: Bool
}

enum LifeRules {
    static func recap(_ input: [AdventureActivity], interval: DateInterval, now: Date = Date()) -> LifeRecap {
        let walks = AdventureRules.eligibleActivities(input, now: now).filter {
            $0.startedAt >= interval.start && $0.startedAt < interval.end
        }
        return LifeRecap(count: walks.count, distanceMeters: walks.reduce(0) { $0 + $1.distanceMeters },
                         seconds: walks.reduce(0) { $0 + $1.duration },
                         areas: walks.reduce(into: Set<String>()) { $0.formUnion($1.cells) }.count,
                         longest: walks.map(\.distanceMeters).max())
    }

    static func suggestedMinutes(_ input: [AdventureActivity], now: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.date(byAdding: .day, value: -28, to: now) ?? now
        let minutes = AdventureRules.eligibleActivities(input, now: now)
            .filter { $0.isWalk && $0.startedAt >= start }.map { $0.duration / 60 }.sorted()
        guard !minutes.isEmpty else { return 10 }
        return min(30, max(1, Int(minutes[minutes.count / 2].rounded(.down))))
    }

    /// Missing readings stay nil. Average never treats missing days as zero.
    static func weekReadings(_ days: [Date: Int], now: Date, calendar: Calendar = .current) -> [(date: Date, steps: Int?)] {
        (0...6).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)) else { return nil }
            return (day, days[day])
        }
    }

    static func quarter(now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard let month = calendar.dateInterval(of: .month, for: now)?.start,
              let start = calendar.date(byAdding: .month, value: -((calendar.component(.month, from: now) - 1) % 3), to: month),
              let end = calendar.date(byAdding: .month, value: 3, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func villageLevel(meters: Double) -> Int { Int(min(1_000_000_000_000, max(0, meters.isFinite ? meters : 0)) / 20_000) + 1 }
    static func villageProgress(meters: Double) -> Double {
        guard meters.isFinite, meters >= 0 else { return 0 }
        return meters.truncatingRemainder(dividingBy: 20_000) / 20_000
    }
    static func badges(summary: AdventureRules.Summary, plots: Int) -> [LifeBadge] {
        [
            .init(id: "first", title: "First steps", symbol: "shoeprints.fill", requirement: "Save an activity", earned: !summary.activities.isEmpty),
            .init(id: "streak", title: "Seven days", symbol: "flame.fill", requirement: "Meet your step goal on seven days in a streak", earned: summary.bestStreak >= 7),
            .init(id: "area", title: "Trailblazer", symbol: "map.fill", requirement: "Explore 20 recorded GPS areas", earned: summary.distinctCells >= 20),
            .init(id: "fifty", title: "50 km club", symbol: "medal.fill", requirement: "Retain 50 km of recorded distance", earned: summary.totalMeters >= 50_000),
            .init(id: "world", title: "World builder", symbol: "tree.fill", requirement: "Place five decorations", earned: plots >= 5),
            .init(id: "hundred", title: "100 km club", symbol: "mountain.2.fill", requirement: "Retain 100 km of recorded distance", earned: summary.totalMeters >= 100_000)
        ]
    }
}
