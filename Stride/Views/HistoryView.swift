import SwiftUI
import MapKit
import Charts
import UIKit

@MainActor
struct HistoryView: View {
    @EnvironmentObject private var history: WorkoutStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var deleteCandidate: Workout?
    @State private var confirmDelete = false
    @State private var period: HistoryPeriod = .all
    @State private var kind: ActivityKind? = nil

    private var filtered: [Workout] {
        history.workouts.filter { period.includes($0.startedAt) && (kind == nil || $0.activityKind == kind) }
    }

    private struct DistanceDay: Identifiable {
        let date: Date
        let meters: Double
        var id: Date { date }
    }

    private var dayTotals: [DistanceDay] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.startedAt) }
        return grouped.map { day, workouts in
            DistanceDay(date: day, meters: workouts.reduce(0) { $0 + $1.distanceMeters })
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        List {
            if let error = history.error {
                Section {
                    Text(error).foregroundStyle(.red).font(.subheadline)
                    Button("Retry saving") { history.retrySave() }
                }
            }
            if !history.archive.days.isEmpty {
                Section("Daily step archive") {
                    let grouped = Dictionary(grouping: history.archive.days) { Calendar.current.startOfDay(for: $0.date) }
                    ForEach(grouped.keys.sorted(by: >).prefix(7).map { $0 }, id: \.self) { day in
                        let count = grouped[day]?.map(\.steps).max() ?? 0
                        LabeledContent(day.formatted(date: .abbreviated, time: .omitted), value: count.formatted() + " steps")
                    }
                    Text("Highest available single-device reading per day; devices are not added together.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Date range", selection: $period) {
                    ForEach(HistoryPeriod.allCases) { value in
                        Text(value.label).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Activity type", selection: $kind) {
                    Text("All").tag(nil as ActivityKind?)
                    ForEach(ActivityKind.allCases) { activity in
                        Text(activity.label).tag(Optional(activity))
                    }
                }
                .pickerStyle(.segmented)
            }
            if filtered.isEmpty {
                Section {
                    ContentUnavailableView(
                        history.workouts.isEmpty ? "No recorded activities yet" : "No matching activities",
                        systemImage: "figure.walk.motion",
                        description: Text(history.workouts.isEmpty ? "Start an activity from the Track tab." : "Choose a wider date range or another activity type.")
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    summary
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        .listRowBackground(Theme.card)
                }
                Section("Distance by day (\(unit.short))") {
                    Chart(dayTotals) { entry in
                        BarMark(x: .value("Date", entry.date, unit: .day),
                                y: .value("Distance", entry.meters / unit.factor))
                            .foregroundStyle(Theme.accent)
                            .cornerRadius(4)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4))
                    }
                    .frame(height: 150)
                    .padding(.vertical, 7)
                }
                Section("Best efforts in this selection") {
                    LabeledContent("Longest distance",
                                   value: unit.distance(filtered.map(\.distanceMeters).max() ?? 0) + " " + unit.short)
                    let qualifying = filtered.filter { $0.distanceMeters >= 500 && $0.duration > 0 }
                    if let best = qualifying.min(by: {
                        $0.duration / $0.distanceMeters < $1.duration / $1.distanceMeters
                    }) {
                        LabeledContent("Fastest average pace (500 m or more)",
                                       value: unit.pace(duration: best.duration, meters: best.distanceMeters) + " /" + unit.short)
                    }
                }
                Section("Saved activities") {
                    ForEach(filtered) { workout in
                        NavigationLink {
                            WorkoutDetailView(workout: workout)
                        } label: {
                            workoutRow(workout)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteCandidate = workout
                                confirmDelete = true
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .confirmationDialog("Delete this activity?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete activity", role: .destructive) {
                if let deleteCandidate { history.delete(deleteCandidate) }
                deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text("The saved route and statistics will be removed from this device's app history.")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(title: period.label + " activity")
            HStack {
                summaryMetric(value: filtered.count.formatted(), label: "Activities")
                Divider()
                summaryMetric(value: unit.distance(filtered.reduce(0) { $0 + $1.distanceMeters }), label: unit.short + " total")
                Divider()
                summaryMetric(value: Display.duration(filtered.reduce(0) { $0 + $1.duration }), label: "Active time")
            }
            let knownSteps = filtered.compactMap(\.steps)
            HStack {
                Text(knownSteps.count == filtered.count ? "Recorded steps" : "Steps from available walks")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(knownSteps.isEmpty ? "—" : knownSteps.reduce(0, +).formatted()).font(.headline.monospacedDigit())
            }
        }
        .padding(.vertical, 4)
    }

    private func summaryMetric(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 23, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func workoutRow(_ workout: Workout) -> some View {
        HStack(spacing: 13) {
            RouteThumbnail(segments: workout.segments)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 5) {
                Text(workout.activityKind.label).font(.headline)
                Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(Display.duration(workout.duration)) · \(Display.count(workout.steps)) steps")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(unit.distance(workout.distanceMeters)) \(unit.short)")
                .font(.subheadline.bold()).monospacedDigit()
        }
        .padding(.vertical, 7)
    }
}

@MainActor
struct WorkoutDetailView: View {
    let workout: Workout
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @AppStorage("satelliteMap") private var satellite = false
    @State private var exportFile: ExportFile?
    @State private var temporaryExportURL: URL?
    @State private var exportFailed = false

    private struct ExportFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(workout.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.title2.bold())
                    Text(workout.startedAt.formatted(date: .omitted, time: .shortened) + " – " + workout.endedAt.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if workout.routePointCount > 0 {
                    Map(initialPosition: .automatic) {
                        ForEach(workout.segments) { segment in
                            if segment.coordinates.count >= 2 {
                                MapPolyline(coordinates: segment.coordinates)
                                    .stroke(Color(red: 0.05, green: 0.55, blue: 0.37), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                            }
                        }
                        if let first = workout.segments.first?.points.first {
                            Marker("Start", systemImage: "flag.fill", coordinate: first.coordinate).tint(.green)
                        }
                        if workout.routePointCount > 1, let last = workout.segments.last?.points.last {
                            Marker("Finish", systemImage: "flag.checkered", coordinate: last.coordinate).tint(.orange)
                        }
                    }
                    .mapControls { MapCompass(); MapScaleView() }
                    .mapStyle(satellite ? .hybrid(elevation: .flat) : .standard(elevation: .flat))
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    NavigationLink { RouteReplayView(workout: workout) } label: {
                        Label("Replay route", systemImage: "play.circle.fill")
                    }.buttonStyle(PrimaryButtonStyle())
                    Picker("Map style", selection: $satellite) {
                        Text("Map").tag(false)
                        Text("Satellite").tag(true)
                    }
                    .pickerStyle(.segmented)
                } else {
                    ContentUnavailableView("No GPS route", systemImage: "map",
                        description: Text("No accurate GPS fixes were recorded during this walk."))
                        .frame(maxWidth: .infinity, minHeight: 210)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    MetricCard(title: "GPS distance", value: unit.distance(workout.distanceMeters), unit: unit.short, icon: "location")
                    MetricCard(title: "Duration", value: Display.duration(workout.duration), unit: "active time", icon: "timer")
                    MetricCard(title: "Steps", value: Display.count(workout.steps), unit: "during this activity", icon: "shoeprints.fill")
                    MetricCard(title: "Average pace", value: unit.pace(duration: workout.duration, meters: workout.distanceMeters), unit: "min / \(unit.short)", icon: "speedometer")
                    MetricCard(title: "Average speed", value: unit.speed(duration: workout.duration, meters: workout.distanceMeters), unit: unit.short + "/h", icon: "gauge.with.dots.needle.33percent")
                    MetricCard(title: "Elevation gain", value: unit.elevation(workout.elevationGain), unit: unit.elevationUnit + " · estimated", icon: "mountain.2")
                }
                let splits = RouteAnalysis.splits(workout.segments, unitMeters: unit.factor)
                if !splits.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Distance splits", subtitle: "GPS-based estimates per \(unit.short); pauses excluded")
                        ForEach(splits) { split in
                            HStack {
                                Text(split.complete ? "\(split.index)" : "\(split.index) · partial")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(unit.distance(split.meters) + " " + unit.short)
                                    .foregroundStyle(.secondary)
                                Text(Display.duration(split.seconds))
                                    .fontWeight(.semibold).monospacedDigit()
                            }
                            .font(.subheadline)
                            if split.id != splits.last?.id { Divider() }
                        }
                    }
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                }
                if workout.routePointCount > 0 {
                    Button { shareGPX() } label: {
                        Label("Share GPX route", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("The exported GPX contains precise GPS locations and timestamps. Share only with people or services you trust.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text("Paused periods are excluded from recorded metrics. Distance and elevation are estimates.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle(workout.activityKind.label + " details")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $exportFile, onDismiss: cleanExport) { file in
            RouteShareSheet(url: file.url)
        }
        .alert("Could not create GPX", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try sharing the route again.")
        }
    }

    private func shareGPX() {
        do {
            let url = try GPXExport.write(workout)
            temporaryExportURL = url
            exportFile = ExportFile(url: url)
        } catch { exportFailed = true }
    }

    private func cleanExport() {
        if let url = temporaryExportURL {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryExportURL = nil
    }
}

struct RouteShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
