import Foundation

/// Only an in-memory projection of existing saved activity. No new GPS database.
struct AdventureActivity: Identifiable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let distanceMeters: Double
    let steps: Int?
    let isWalk: Bool
    let cells: Set<String>
}

enum VirtualJourney: String, Codable, CaseIterable, Identifiable {
    case delhiAgra, forestTrail, coastalLoop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .delhiAgra: return "Delhi to Agra"
        case .forestTrail: return "Forest trail"
        case .coastalLoop: return "Coastal loop"
        }
    }
    var targetMeters: Double {
        switch self {
        case .delhiAgra: return 200_000
        case .forestTrail: return 30_000
        case .coastalLoop: return 80_000
        }
    }
    var symbol: String {
        switch self {
        case .delhiAgra: return "flag.checkered"
        case .forestTrail: return "tree.fill"
        case .coastalLoop: return "water.waves"
        }
    }
    var subtitle: String {
        switch self {
        case .delhiAgra: return "200 km virtual challenge"
        case .forestTrail: return "30 km virtual challenge"
        case .coastalLoop: return "80 km virtual challenge"
        }
    }
}

enum GardenDecoration: String, Codable, CaseIterable, Identifiable {
    case oak, flowers, pond, bench, cottage, pine, bridge, fox, windmill, lantern
    var id: String { rawValue }
    var title: String {
        switch self {
        case .oak: return "Oak tree"
        case .flowers: return "Flower patch"
        case .pond: return "Pond"
        case .bench: return "Park bench"
        case .cottage: return "Cottage"
        case .pine: return "Pine grove"
        case .bridge: return "Stone bridge"
        case .fox: return "Fox companion"
        case .windmill: return "Windmill"
        case .lantern: return "Seasonal lantern"
        }
    }
    var cost: Int {
        switch self {
        case .oak: return 20
        case .flowers: return 15
        case .pond: return 40
        case .bench: return 25
        case .cottage: return 120
        case .pine: return 35
        case .bridge: return 75
        case .fox: return 120
        case .windmill: return 180
        case .lantern: return 30
        }
    }
    var requiresPlus: Bool { self == .fox || self == .windmill }
    var symbol: String {
        switch self {
        case .oak: return "tree.fill"
        case .flowers: return "camera.macro"
        case .pond: return "water.waves"
        case .bench: return "chair.lounge.fill"
        case .cottage: return "house.fill"
        case .pine: return "tree.fill"
        case .bridge: return "bridge"
        case .fox: return "pawprint.fill"
        case .windmill: return "windmill"
        case .lantern: return "lantern.fill"
        }
    }
}

/// One non-overlapping window belongs to one journey. A workout must begin and
/// end within that window to count; activity before joining is never backfilled.
struct JourneyWindow: Codable, Equatable {
    let journey: VirtualJourney
    let startedAt: Date
    var endedAt: Date?
}

enum AdventureError: LocalizedError {
    case badState, clockChanged, tooManyWindows, insufficientLeaves, gardenFull, invalidPlot, plusRequired
    var errorDescription: String? {
        switch self {
        case .badState: return "Adventure preferences could not be opened. Existing data has not been changed."
        case .clockChanged: return "Your device clock is earlier than the last journey change. Check your date and time."
        case .tooManyWindows: return "Journey history limit reached."
        case .insufficientLeaves: return "You don’t have enough earned leaves yet."
        case .gardenFull: return "All available spaces are filled. Remove a decoration to make room."
        case .invalidPlot: return "This garden space is unavailable."
        case .plusRequired: return "An active Stride Plus subscription is required for this decoration."
        }
    }
}

struct AdventureState: Codable {
    static let plotCount = 6
    static let plusPlotCount = 12
    static let windowLimit = 4096
    var schemaVersion = 1
    private(set) var selected: VirtualJourney = .delhiAgra
    private(set) var windows: [JourneyWindow] = []
    private(set) var plots: [GardenDecoration?] = Array(repeating: nil, count: AdventureState.plotCount)

    var activeJourney: VirtualJourney? {
        guard let last = windows.last, last.endedAt == nil else { return nil }
        return last.journey
    }
    var filledPlots: Int { plots.compactMap { $0 }.count }
    var spentLeaves: Int { plots.compactMap { $0 }.reduce(0) { $0 + $1.cost } }

    func validate() throws {
        guard schemaVersion == 1, [Self.plotCount, Self.plusPlotCount].contains(plots.count), windows.count <= Self.windowLimit else { throw AdventureError.badState }
        for (i, window) in windows.enumerated() {
            guard window.startedAt.timeIntervalSinceReferenceDate.isFinite else { throw AdventureError.badState }
            if let end = window.endedAt {
                guard end.timeIntervalSinceReferenceDate.isFinite, end >= window.startedAt else { throw AdventureError.badState }
            } else if i != windows.count - 1 || window.journey != selected {
                throw AdventureError.badState
            }
            if i > 0 {
                guard let previousEnd = windows[i-1].endedAt, previousEnd <= window.startedAt else { throw AdventureError.badState }
            }
        }
    }

    /// Start or switch a journey. Returning to the same active journey does not
    /// create an extra interval. Closing/starting is atomic at the same instant.
    mutating func start(_ journey: VirtualJourney, now: Date = Date()) throws {
        try validate()
        if activeJourney == journey { return }
        try checkClock(now)
        guard windows.count < Self.windowLimit else { throw AdventureError.tooManyWindows }
        if activeJourney != nil { windows[windows.count - 1].endedAt = now }
        selected = journey
        windows.append(JourneyWindow(journey: journey, startedAt: now, endedAt: nil))
    }

    mutating func pause(now: Date = Date()) throws {
        try validate()
        guard activeJourney != nil else { return }
        try checkClock(now)
        windows[windows.count - 1].endedAt = now
    }

    private func checkClock(_ now: Date) throws {
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw AdventureError.clockChanged }
        if let last = windows.last, now < (last.endedAt ?? last.startedAt) { throw AdventureError.clockChanged }
    }

    func availableLeaves(earned: Int) -> Int { max(0, max(0, earned) - spentLeaves) }
    func unfundedLeaves(earned: Int) -> Int { max(0, spentLeaves - max(0, earned)) }

    func canPlace(plus: Bool) -> Bool {
        plots.prefix(plus ? Self.plusPlotCount : Self.plotCount).contains { $0 == nil } || (plus && plots.count < Self.plusPlotCount)
    }

    mutating func place(_ decoration: GardenDecoration, earned: Int, plus: Bool = false) throws {
        try validate()
        guard !decoration.requiresPlus || plus else { throw AdventureError.plusRequired }
        guard canPlace(plus: plus) else { throw AdventureError.gardenFull }
        guard availableLeaves(earned: earned) >= decoration.cost else { throw AdventureError.insufficientLeaves }
        if plus && plots.count < Self.plusPlotCount { plots += Array(repeating: nil, count: Self.plusPlotCount - plots.count) }
        let capacity = plus ? Self.plusPlotCount : Self.plotCount
        guard let index = plots.indices.prefix(capacity).first(where: { plots[$0] == nil }) else { throw AdventureError.gardenFull }
        plots[index] = decoration
    }

    /// Decorations are reversible local unlocks; removing one releases its spent
    /// balance, subject to earnings still supported by the retained archive.
    mutating func remove(at index: Int) throws {
        try validate()
        guard plots.indices.contains(index), plots[index] != nil else { throw AdventureError.invalidPlot }
        plots[index] = nil
    }

    /// Binary search by activity start through validated, sorted windows.
    func journey(for activity: AdventureActivity, now: Date) -> VirtualJourney? {
        var low = 0
        var high = windows.count
        while low < high {
            let mid = low + (high - low) / 2
            if windows[mid].startedAt <= activity.startedAt { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let window = windows[low - 1]
        guard activity.endedAt <= min(window.endedAt ?? now, now),
              activity.endedAt > activity.startedAt else { return nil }
        return window.journey
    }

    func progress(activities: [AdventureActivity], deleted: Set<UUID> = [], now: Date = Date()) -> [VirtualJourney: Double] {
        // Never allocate against an invalid persisted window history.
        guard (try? validate()) != nil else { return [:] }
        var totals: [VirtualJourney: Double] = [:]
        for activity in AdventureRules.eligibleActivities(activities, deleted: deleted, now: now) {
            guard let journey = journey(for: activity, now: now) else { continue }
            totals[journey] = min(journey.targetMeters, totals[journey, default: 0] + activity.distanceMeters)
        }
        return totals
    }
}

enum AdventureRules {
    /// Saved activity IDs are the deduplication key. Imported/synced records
    /// behave like local ones; tombstones and malformed/future entries do not count.
    static func eligibleActivities(_ activities: [AdventureActivity], deleted: Set<UUID> = [],
                                   now: Date = Date()) -> [AdventureActivity] {
        var seen = Set<UUID>()
        return activities.filter { activity in
            guard !deleted.contains(activity.id),
                  activity.startedAt.timeIntervalSinceReferenceDate.isFinite,
                  activity.endedAt.timeIntervalSinceReferenceDate.isFinite,
                  activity.startedAt < activity.endedAt, activity.endedAt <= now,
                  activity.duration.isFinite, activity.duration > 0, activity.duration <= 366 * 24 * 60 * 60,
                  activity.distanceMeters.isFinite, activity.distanceMeters >= 0,
                  activity.distanceMeters <= 10_000_000 else { return false }
            return seen.insert(activity.id).inserted
        }
    }

    struct DailyBest {
        let date: Date
        let steps: Int
    }

    struct Summary {
        let activities: [AdventureActivity]
        let totalMeters: Double
        let distinctCells: Int
        let earnedLeaves: Int
        let longestWalk: AdventureActivity?
        let longestRun: AdventureActivity?
        let longestActivity: AdventureActivity?
        let mostCells: AdventureActivity?
        let dailyBest: DailyBest?
        let bestStreak: Int
    }

    static func summarize(_ input: [AdventureActivity], deleted: Set<UUID> = [],
                          dailySteps: [Date: Int], bestStreak: Int, now: Date = Date()) -> Summary {
        let activities = eligibleActivities(input, deleted: deleted, now: now).sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt < $1.startedAt
        }
        // Saturate only for pathological archive sizes, to keep integer rewards safe.
        let total = activities.reduce(0.0) { min(1_000_000_000_000, $0 + $1.distanceMeters) }
        var cells = Set<String>()
        for activity in activities { cells.formUnion(activity.cells) }
        let best = dailySteps.filter { $0.key <= now && $0.key.timeIntervalSinceReferenceDate.isFinite && $0.value >= 0 }
            .sorted { $0.key < $1.key }.max { $0.value < $1.value }
        return Summary(activities: activities, totalMeters: total, distinctCells: cells.count,
                       earnedLeaves: Int(floor(total / 1000)) * 10,
                       longestWalk: activities.filter { $0.isWalk && $0.distanceMeters > 0 }.max { $0.distanceMeters < $1.distanceMeters },
                       longestRun: activities.filter { !$0.isWalk && $0.distanceMeters > 0 }.max { $0.distanceMeters < $1.distanceMeters },
                       longestActivity: activities.max { $0.duration < $1.duration },
                       mostCells: activities.filter { !$0.cells.isEmpty }.max { $0.cells.count < $1.cells.count },
                       dailyBest: best.map { DailyBest(date: $0.key, steps: $0.value) },
                       bestStreak: max(0, bestStreak))
    }
}
