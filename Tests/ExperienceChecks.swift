import Foundation

@main
struct ExperienceChecks {
    static func main() throws {
        var layout = DashboardLayout("!streak,distance,distance,unknown,activeTime")
        precondition(layout.ordered.count == DashboardMetric.allCases.count)
        precondition(layout.ordered.first == .streak)
        precondition(!layout.visible.contains(.streak))
        layout.setVisible(.streak, true)
        layout.move(.distance, by: -1)
        precondition(layout.ordered.first == .distance)
        precondition(DashboardLayout(layout.encoded).visible == layout.visible)
        var hidden = DashboardLayout(DashboardLayout.defaultValue)
        for metric in DashboardMetric.allCases { hidden.setVisible(metric, false) }
        precondition(DashboardLayout(hidden.encoded).visible.isEmpty)
        precondition(GoalPreference.normalized(-1) == GoalPreference.limits.lowerBound)
        precondition(GoalPreference.normalized(999_999) == GoalPreference.limits.upperBound)
        let now = Date(timeIntervalSince1970: 1_000)
        let since = now.addingTimeInterval(-61)
        precondition(WalkSuggestionRule.shouldSuggest(walking: true, reliable: true, since: since, now: now, lastSuggestion: nil, active: true, idle: true))
        precondition(!WalkSuggestionRule.shouldSuggest(walking: true, reliable: true, since: now, now: now, lastSuggestion: nil, active: true, idle: true))
        precondition(!WalkSuggestionRule.shouldSuggest(walking: true, reliable: true, since: since, now: now, lastSuggestion: now, active: true, idle: true))
        precondition(!WalkSuggestionRule.shouldSuggest(walking: true, reliable: true, since: since, now: now, lastSuggestion: nil, active: false, idle: true))
        precondition(!WalkSuggestionRule.shouldSuggest(walking: true, reliable: true, since: since, now: now, lastSuggestion: nil, active: true, idle: false))
        let package = OfflineMapPackage(schemaVersion: 1, name: "Fixture", attribution: "Synthetic geometry",
            licenseURL: "https://example.org/license", paths: [.init(kind: .road, coordinates: [[12, 34], [12.01, 34.01]])])
        let encoded = try JSONEncoder().encode(package)
        let decoded = try OfflineMapPackage.decode(encoded)
        precondition(decoded == package)
        precondition(decoded.bounds?.east == 12.01)
        precondition(OfflineMapPackage.secureURL("http://example.org") == nil)
        precondition(OfflineMapPackage.secureURL("https://user:password@example.org") == nil)
        precondition((try? OfflineMapPackage.decode(Data(count: OfflineMapPackage.byteLimit + 1))) == nil)
        let invalid = OfflineMapPackage(schemaVersion: 1, name: "Fixture", attribution: "Synthetic geometry",
            licenseURL: "https://example.org/license", paths: [.init(kind: .road, coordinates: [[12, 34], [181, 34]])])
        let invalidEncoded = try JSONEncoder().encode(invalid)
        precondition((try? OfflineMapPackage.decode(invalidEncoded)) == nil)
        print("PASS: dashboard ordering and persistence, goal limits, walk suggestion gates, and offline vector package validation")
    }
}
