import Foundation

enum StrideAppearance: String, CaseIterable, Identifiable {
    case system, light, dark, amoled
    var id: String { rawValue }
    var title: String {
        switch self { case .system: return "System"; case .light: return "Light"; case .dark: return "Dark"; case .amoled: return "AMOLED" }
    }
    static let key = "stride.appearance"
}

enum DashboardMetric: String, CaseIterable, Identifiable {
    case distance, activeTime, streak, explored, floors, activities
    var id: String { rawValue }
    var title: String {
        switch self {
        case .distance: return "Distance"
        case .activeTime: return "Active time"
        case .streak: return "Goal streak"
        case .explored: return "Areas explored"
        case .floors: return "Floors climbed"
        case .activities: return "Activities"
        }
    }
}

struct DashboardLayout {
    static let key = "stride.dashboard.layout"
    static let defaultValue = DashboardMetric.allCases.map(\.rawValue).joined(separator: ",")
    var ordered: [DashboardMetric]
    var hidden: Set<DashboardMetric>

    init(_ stored: String) {
        var seen = Set<DashboardMetric>()
        var order: [DashboardMetric] = []
        var hidden: Set<DashboardMetric> = []
        for token in stored.split(separator: ",") {
            let off = token.hasPrefix("!")
            let raw = off ? String(token.dropFirst()) : String(token)
            guard let metric = DashboardMetric(rawValue: raw),
                  seen.insert(metric).inserted else { continue }
            order.append(metric)
            if off { hidden.insert(metric) }
        }
        // Newly introduced metrics show up at the end; malformed entries are ignored.
        order += DashboardMetric.allCases.filter { !seen.contains($0) }
        self.ordered = order
        self.hidden = hidden
    }

    var visible: [DashboardMetric] { ordered.filter { !hidden.contains($0) } }
    var encoded: String { ordered.map { (hidden.contains($0) ? "!" : "") + $0.rawValue }.joined(separator: ",") }

    mutating func move(_ metric: DashboardMetric, by offset: Int) {
        guard let i = ordered.firstIndex(of: metric), (-1...1).contains(offset), ordered.indices.contains(i + offset) else { return }
        ordered.swapAt(i, i + offset)
    }
    mutating func setVisible(_ metric: DashboardMetric, _ visible: Bool) {
        if visible { hidden.remove(metric) } else { hidden.insert(metric) }
    }
}

enum GoalPreference {
    static let limits = 500...40000
    static let presets = [4000, 6000, 8000, 10000]
    static func normalized(_ value: Int) -> Int { min(limits.upperBound, max(limits.lowerBound, value)) }
}

/// No GPS is started automatically. A detected walking bout only offers a suggestion.
struct WalkSuggestionRule {
    static let minimumDuration: TimeInterval = 60
    static let cooldown: TimeInterval = 600
    static func shouldSuggest(walking: Bool, reliable: Bool, since: Date, now: Date,
                              lastSuggestion: Date?, active: Bool, idle: Bool) -> Bool {
        guard active, idle, walking, reliable, now.timeIntervalSince(since) >= minimumDuration else { return false }
        return lastSuggestion.map { now.timeIntervalSince($0) >= cooldown } ?? true
    }
}
