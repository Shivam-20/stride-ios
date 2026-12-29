import SwiftUI
import WidgetKit
import ActivityKit

struct StrideEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}
struct StrideTimeline: TimelineProvider {
    func placeholder(in context: Context) -> StrideEntry {
        StrideEntry(date: Date(), snapshot: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (StrideEntry) -> Void) {
        completion(StrideEntry(date: Date(), snapshot: WidgetSnapshotFile.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StrideEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotFile.load()
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? next
        completion(Timeline(entries: [
            StrideEntry(date: now, snapshot: snapshot),
            StrideEntry(date: tomorrow, snapshot: nil)
        ], policy: .after(min(next, tomorrow))))
    }
}

enum WidgetMetric: String {
    case steps = "Steps", streak = "Streak", explore = "Explore"
    var icon: String {
        switch self { case .steps: return "shoeprints.fill"; case .streak: return "flame.fill"; case .explore: return "map.fill" }
    }
}
struct StrideWidgetContent: View {
    let entry: StrideEntry
    let metric: WidgetMetric
    @Environment(\.widgetFamily) private var family
    private let lime = Color(red: 0.85, green: 0.98, blue: 0.57)
    private var valid: WidgetSnapshot? {
        guard let snapshot = entry.snapshot, Calendar.current.isDate(snapshot.date, inSameDayAs: entry.date) else { return nil }
        return snapshot
    }
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                if metric == .steps {
                    Gauge(value: progress) {
                        Image(systemName: metric.icon)
                    } currentValueLabel: {
                        Text(compactValue).font(.caption2.bold()).minimumScaleFactor(0.5)
                    }.gaugeStyle(.accessoryCircular)
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 2) {
                            Image(systemName: metric.icon).font(.caption)
                            Text(compactValue).font(.caption.bold()).minimumScaleFactor(0.5)
                        }
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    Label(metric.rawValue, systemImage: metric.icon).font(.caption)
                    Text(fullValue).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
                    if metric == .steps, valid?.steps != nil { ProgressView(value: progress) }
                    else { Text(valid == nil ? "Open Stride" : "Local activity").font(.caption2) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryInline:
                Label(fullValue, systemImage: metric.icon)
            default:
                homeContent
            }
        }.privacySensitive()
            .containerBackground(for: .widget) { Color(red: 0.08, green: 0.22, blue: 0.14) }
    }

    private var progress: Double {
        guard let snapshot = valid else { return 0 }
        switch metric {
        case .steps: return min(1, max(0, Double(snapshot.steps ?? 0) / Double(max(1, snapshot.goal))))
        case .streak: return min(1, Double(max(0, snapshot.streak)) / 7)
        case .explore: return Double(max(0, snapshot.cells) % 10) / 10
        }
    }
    private var compactValue: String {
        guard let snapshot = valid else { return "—" }
        switch metric {
        case .steps: return snapshot.steps.map { $0.formatted(.number.notation(.compactName)) } ?? "—"
        case .streak: return String(snapshot.streak)
        case .explore: return String(snapshot.cells)
        }
    }
    private var fullValue: String {
        guard let snapshot = valid else { return "Stride —" }
        switch metric {
        case .steps: return snapshot.steps.map { $0.formatted() + " steps" } ?? "— steps"
        case .streak: return "\(snapshot.streak) day streak"
        case .explore: return "\(snapshot.cells) areas"
        }
    }
    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("stride.").font(.headline.bold()); Spacer(); Image(systemName: metric.icon).foregroundStyle(lime) }
            Spacer(minLength: 0)
            if let snapshot = valid {
                switch metric {
                case .steps:
                    Text(snapshot.steps?.formatted() ?? "—").font(.system(size: 30, weight: .bold)).minimumScaleFactor(0.45)
                    ProgressView(value: Double(min(max(snapshot.steps ?? 0, 0), max(1, snapshot.goal))), total: Double(max(1, snapshot.goal))).tint(lime)
                    Text("of \(snapshot.goal.formatted()) steps").font(.caption)
                case .streak:
                    Text("\(snapshot.streak) days").font(.title.bold()).minimumScaleFactor(0.6)
                    Text("Daily goal streak").font(.caption)
                case .explore:
                    Text(snapshot.cells.formatted()).font(.title.bold()).minimumScaleFactor(0.6)
                    Text("Areas explored").font(.caption)
                }
                Text("Updated " + snapshot.savedAt.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.white.opacity(0.75))
            } else {
                Text("—").font(.largeTitle.bold())
                Text("Open Stride to enable or refresh").font(.caption)
            }
        }
        .foregroundStyle(.white)
    }
}
// WidgetKit requires each Widget type to have a zero-argument initializer.
// Keep stable kinds and separate discoverable types while sharing rendering.
@MainActor
private func progressConfiguration(_ metric: WidgetMetric) -> some WidgetConfiguration {
    StaticConfiguration(kind: "Stride" + metric.rawValue, provider: StrideTimeline()) { entry in
        StrideWidgetContent(entry: entry, metric: metric)
    }.configurationDisplayName("Stride " + metric.rawValue)
        .description("Your local Stride activity summary.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
}

struct StepsWidget: Widget {
    var body: some WidgetConfiguration { progressConfiguration(.steps) }
}
struct StreakWidget: Widget {
    var body: some WidgetConfiguration { progressConfiguration(.streak) }
}
struct ExploreWidget: Widget {
    var body: some WidgetConfiguration { progressConfiguration(.explore) }
}

struct StrideActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StrideLiveAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack { Label("Stride " + context.attributes.activityName, systemImage: "figure.walk").font(.headline); Spacer(); Text(context.state.status).font(.caption) }
                HStack(alignment: .top) {
                    VStack(alignment: .leading) { activityTime(context.state, stale: context.isStale); Text("Elapsed").font(.caption) }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(kilometers(context.state.distanceMeters)).font(.title2.bold())
                        Text(context.state.steps.map { "\($0) steps" } ?? "Steps unavailable").font(.caption)
                    }
                }
                if context.isStale { Text("Open Stride to refresh").font(.caption2) }
            }.padding(15).activityBackgroundTint(Color(red: 0.08, green: 0.22, blue: 0.14)).foregroundStyle(.white)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(context.attributes.activityName, systemImage: "figure.walk").font(.caption) }
                DynamicIslandExpandedRegion(.trailing) { Text(kilometers(context.state.distanceMeters)).font(.headline) }
                DynamicIslandExpandedRegion(.center) { activityTime(context.state, stale: context.isStale) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.isStale ? "Open Stride to refresh" : context.state.status).font(.caption) }
            } compactLeading: {
                Image(systemName: "figure.walk")
            } compactTrailing: {
                Text(kilometers(context.state.distanceMeters)).font(.caption2)
            } minimal: {
                Image(systemName: "figure.walk")
            }.keylineTint(.green)
        }
    }
    @ViewBuilder private func activityTime(_ state: StrideLiveAttributes.ContentState, stale: Bool) -> some View {
        if let anchor = state.timerAnchor, !stale {
            Text(anchor, style: .timer).font(.title2.bold()).monospacedDigit()
        } else {
            let seconds = max(0, Int(state.elapsed))
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60)).font(.title2.bold()).monospacedDigit()
        }
    }
    private func kilometers(_ meters: Double) -> String { (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km" }
}
@main
struct StrideWidgets: WidgetBundle {
    var body: some Widget {
        StepsWidget()
        StreakWidget()
        ExploreWidget()
        StrideActivityWidget()
    }
}
