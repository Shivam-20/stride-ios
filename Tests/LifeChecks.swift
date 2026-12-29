import Foundation
import CoreLocation

@main
struct LifeChecks {
    static func main() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15))!
        let today = cal.startOfDay(for: now)
        let before = today.addingTimeInterval(-86_400)
        func activity(_ start: Date, meters: Double = 2000, duration: Double = 900, walk: Bool = true) -> AdventureActivity {
            .init(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(duration),
                  duration: duration, distanceMeters: meters, steps: nil, isWalk: walk, cells: ["1:2","1:3"])
        }
        let a = activity(before), b = activity(today), future = activity(now.addingTimeInterval(1))
        let summary = AdventureRules.summarize([a,a,b,future], dailySteps: [:], bestStreak: 0, now: now)
        let recap = LifeRules.recap(summary.activities, interval: cal.dateInterval(of: .month, for: now)!, now: now)
        precondition(recap.count == 2 && recap.distanceMeters == 4000 && recap.areas == 2 && recap.seconds == 1800)
        let monthEnd = cal.dateInterval(of: .month, for: now)!.end
        let next = activity(monthEnd)
        precondition(LifeRules.recap([a,b,next], interval: cal.dateInterval(of: .month, for: now)!, now: monthEnd.addingTimeInterval(1000)).count == 2)
        precondition(LifeRules.quarter(now: now, calendar: cal)?.end == monthEnd)
        precondition(LifeRules.weekReadings([today:100], now: now, calendar: cal).filter { $0.steps != nil }.count == 1)
        print("PASS: actual recap, month boundary, quarter and unavailable readings")

        var state = LifeState()
        try state.toggleRecovery(now: before, calendar: cal)
        let earlier = before.addingTimeInterval(-86_400)
        let strides = Engagement.streaks([earlier:8000,today:8000], goal: 8000, now: now, calendar: cal, recoveryDays: state.recoveryDays)
        precondition(strides.current == 2 && strides.longest == 2)
        precondition(Engagement.streaks([earlier:8000,today:8000], goal: 8000, now: now, calendar: cal).current == 1)
        do { try state.toggleRecovery(now: now, calendar: cal); preconditionFailure("Repeated recovery") } catch {}
        try state.toggleRecovery(now: before, calendar: cal)
        precondition(state.recoveryDays.isEmpty)
        print("PASS: recovery bridges without awarding a goal day; rolling cap")

        state.join(now: today, adaptive: false, activities: [a,b], calendar: cal)
        precondition(state.challenge?.progress([a,b,b], now: now, calendar: cal) == 1)
        precondition(state.challenge?.progress([a,b], now: now.addingTimeInterval(8*86400), calendar: cal) == 0)
        state.join(now: today, adaptive: true, activities: [a,b], calendar: cal)
        precondition(state.challenge?.minutes == 15)
        precondition(state.challenge?.progress([a,b], now: now, calendar: cal) == 1)
        let restored = try JSONDecoder().decode(LifeState.self, from: JSONEncoder().encode(state))
        try restored.validate()
        precondition(restored.challenge == state.challenge)
        print("PASS: unique completed walks, no pre-join credit, weekly expiry, adaptive goal, local preferences")

        var garden = AdventureState()
        try garden.place(.oak, earned: 2000)
        do { try garden.place(.fox, earned: 2000); preconditionFailure("Plus gate") } catch {}
        for _ in 0..<5 { try garden.place(.flowers, earned: 2000) }
        precondition(!garden.canPlace(plus: false) && garden.canPlace(plus: true))
        try garden.place(.fox, earned: 2000, plus: true)
        precondition(garden.plots.count == 12 && garden.filledPlots == 7)
        try garden.validate()
        precondition(!garden.canPlace(plus: false))
        try garden.remove(at: 6)
        precondition(garden.spentLeaves == 95)
        precondition(LifeRules.villageLevel(meters: 40000) == 3)
        precondition(LifeRules.badges(summary: summary, plots: 0).filter(\.earned).count == 1)
        print("PASS: legacy economy, Plus expansion and lapse, village growth, earned badges")

        func workout(_ lat: Double, _ time: Date, gps: Bool = true) -> Workout {
            let points = [lat,lat+0.001].map { latitude in
                RoutePoint(location: CLLocation(coordinate: .init(latitude: latitude, longitude: 77.1), altitude: 0,
                    horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: time))
            }
            return Workout(startedAt: time, endedAt: time.addingTimeInterval(600), duration: 600, steps: 500,
                           distanceMeters: 1000, segments: gps ? [RouteSegment(points: points)] : [])
        }
        let recent = workout(28.1, today), nearby = workout(28.11, before), far = workout(29.1, before), deleted = workout(28.12, before), noGPS = workout(28.1, before, gps: false)
        let raw = [nearby, recent, recent, far, deleted, noGPS]
        let archive = AdventureArchiveData.build(workouts: raw, deleted: [deleted.id], now: now)
        let retained = LifeArchiveData.retained(raw, activities: archive.activities)
        let routes = LifeArchiveData.suggestedRoutes(retained)
        precondition(retained.count == 4 && !retained.contains { $0.id == deleted.id })
        precondition(routes.map(\.id) == [recent.id, nearby.id])
        precondition(LifeArchiveData.suggestedRoutes([noGPS]).isEmpty)
        print("PASS: real stored route suggestions exclude distant, deleted, duplicate, and missing GPS")
    }
}
