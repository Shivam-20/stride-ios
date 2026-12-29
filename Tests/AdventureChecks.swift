// Standalone Foundation-only checks. swiftc Stride/Models/AdventureModels.swift Tests/AdventureChecks.swift -o /tmp/stride-adventure && /tmp/stride-adventure
import Foundation

@main
struct AdventureChecks {
    static func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + seconds) }

    static func activity(_ from: Double, _ to: Double, _ distance: Double, id: UUID = UUID(),
                         walk: Bool = true, cells: Set<String> = [], duration: Double? = nil) -> AdventureActivity {
        AdventureActivity(id: id, startedAt: date(from), endedAt: date(to), duration: duration ?? (to - from),
                          distanceMeters: distance, steps: nil, isWalk: walk, cells: cells)
    }

    static func expectError(_ label: String, _ check: () throws -> Void) {
        do { try check(); preconditionFailure("Expected error: " + label) }
        catch { print("PASS: rejects " + label) }
    }

    static func main() throws {
        let now = date(1000)
        let before = activity(-200, -100, 5000, cells: ["1:1", "1:2"])
        let first = activity(110, 200, 1200, cells: ["1:2", "1:3"])
        let crossing = activity(190, 310, 900, cells: ["1:4"])
        let duringPause = activity(310, 340, 600)
        let second = activity(410, 490, 1800, walk: false, cells: ["1:2", "1:4", "1:5"])
        let afterResume = activity(610, 650, 300)
        let future = activity(1100, 1200, 9999)
        let invalid = activity(100, 105, .nan)
        let zeroDuration = activity(199, 200, 1000, duration: 0)
        let invalidHuge = activity(200, 210, .infinity)
        let input = [before, first, first, crossing, duringPause, second, afterResume, future, invalid, zeroDuration, invalidHuge]
        let summary = AdventureRules.summarize(input, dailySteps: [date(-50): 8000, date(0): 12500, date(1200): 50000],
                                               bestStreak: 4, now: now)
        precondition(summary.activities.count == 6)
        precondition(summary.totalMeters == 9800)
        precondition(summary.distinctCells == 5)
        precondition(summary.earnedLeaves == 90)
        precondition(summary.longestWalk?.id == before.id && summary.longestRun?.id == second.id)
        precondition(summary.longestActivity?.id == crossing.id)
        precondition(summary.mostCells?.id == second.id)
        precondition(summary.dailyBest?.steps == 12500 && summary.bestStreak == 4)
        print("PASS: distinct recorded areas, unique completed activities, cumulative leaves and personal records")

        let deleted = AdventureRules.summarize(input, deleted: [before.id, second.id], dailySteps: [:], bestStreak: 0, now: now)
        precondition(deleted.totalMeters == 3000 && deleted.distinctCells == 3 && deleted.earnedLeaves == 30)
        precondition(deleted.longestRun == nil && deleted.dailyBest == nil)
        print("PASS: deleted history, unknown data and empty records")

        var state = AdventureState()
        precondition(state.progress(activities: input, now: now).isEmpty)
        try state.start(.delhiAgra, now: date(100))
        try state.start(.delhiAgra, now: date(150))
        precondition(state.windows.count == 1)
        try state.pause(now: date(300))
        try state.start(.forestTrail, now: date(400))
        try state.start(.delhiAgra, now: date(600))
        precondition(state.windows.count == 3)
        let progress = state.progress(activities: input, now: now)
        precondition(progress[.delhiAgra] == 1500 && progress[.forestTrail] == 1800 && progress[.coastalLoop] == nil)
        precondition(state.progress(activities: input, deleted: [first.id], now: now)[.delhiAgra] == 300)
        precondition(state.activeJourney == .delhiAgra)
        let boundary = activity(590, 600, 200)
        precondition(state.progress(activities: [boundary], now: now)[.forestTrail] == 200)
        let bigger = activity(610, 700, 999_999)
        precondition(state.progress(activities: [bigger], now: now)[.delhiAgra] == VirtualJourney.delhiAgra.targetMeters)
        print("PASS: no pre-join backfill, pause/switch exclusion, resume, single-credit boundaries and target cap")
        expectError("backwards journey clock") { try state.start(.coastalLoop, now: date(500)) }

        // Economy is entirely derived from retained history; existing decor stays
        // on deletion but available credit cannot go below zero.
        try state.place(.oak, earned: 90)
        try state.place(.pond, earned: 90)
        precondition(state.filledPlots == 2 && state.spentLeaves == 60 && state.availableLeaves(earned: 90) == 30)
        precondition(state.availableLeaves(earned: 30) == 0 && state.unfundedLeaves(earned: 30) == 30)
        expectError("spending beyond retained credit") { try state.place(.flowers, earned: 30) }
        try state.remove(at: 1)
        precondition(state.availableLeaves(earned: 30) == 10 && state.filledPlots == 1)
        expectError("nonexistent plot") { try state.remove(at: 99) }
        for _ in 0..<5 { try state.place(.flowers, earned: 200) }
        expectError("full garden") { try state.place(.oak, earned: 200) }
        let encoded = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(AdventureState.self, from: encoded)
        try restored.validate()
        precondition(restored.plots == state.plots && restored.windows == state.windows && restored.selected == state.selected)
        precondition(restored.progress(activities: input, now: now) == progress)
        print("PASS: garden placement, removal, full capacity, no overspending, Codable relaunch")

        var damaged = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        damaged["schemaVersion"] = 99
        let badVersion = try JSONDecoder().decode(AdventureState.self, from: JSONSerialization.data(withJSONObject: damaged))
        expectError("unsupported saved state version") { try badVersion.validate() }
        damaged["schemaVersion"] = 1
        damaged["plots"] = ["oak"]
        let badPlots = try JSONDecoder().decode(AdventureState.self, from: JSONSerialization.data(withJSONObject: damaged))
        expectError("malformed garden size") { try badPlots.validate() }

        damaged = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        var windows = damaged["windows"] as! [[String: Any]]
        windows[1]["startedAt"] = windows[0]["startedAt"]
        damaged["windows"] = windows
        let overlapping = try JSONDecoder().decode(AdventureState.self, from: JSONSerialization.data(withJSONObject: damaged))
        expectError("overlapping journey periods") { try overlapping.validate() }
        precondition(overlapping.progress(activities: input, now: now).isEmpty)
        print("PASS: Adventures model scenarios")
    }
}
