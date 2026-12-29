import SwiftUI
import MapKit
import Charts
import Combine
#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
struct ExploreView: View {
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var membership: MembershipStore
    let showPlans: () -> Void
    @State private var heatmap = false
    @State private var visits: [ExploreVisit] = []
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                SectionTitle(title: "Explore your world", subtitle: "Discover new areas on your recorded routes.")
                NavigationLink { LifeView(initialSection: .explore) } label: { Label("Explore nearby", systemImage: "safari").font(.headline) }
                NavigationLink { AdventuresView(initialSection: .territory) } label: {
                    HStack {
                        Label("Territory & Adventures", systemImage: "flag.fill").font(.headline)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption)
                    }.foregroundStyle(Theme.mint).padding(15)
                        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(.plain)
                NavigationLink { OfflineMapsView() } label: {
                    HStack {
                        Label("Offline map areas", systemImage: "arrow.down.circle")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
                HStack {
                    Picker("Map layer", selection: $heatmap) {
                        Text("Territory").tag(false)
                        Text("Heatmap").tag(true)
                    }.pickerStyle(.segmented)
                    if !membership.isPremium { Image(systemName: "sparkles").foregroundStyle(Theme.accent) }
                }
                .onChange(of: heatmap) { _, enabled in
                    if enabled && !membership.isPremium { heatmap = false; showPlans() }
                }
                .onChange(of: membership.isPremium) { _, active in if !active { heatmap = false } }
                if visits.isEmpty {
                    ContentUnavailableView("Your map starts here", systemImage: "map",
                        description: Text("Record a walk or run to reveal your first area."))
                        .frame(minHeight: 255).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                } else {
                    Map(position: $camera) {
                        ForEach(Array(visits.prefix(400))) { visit in
                            MapPolygon(coordinates: visit.cell.corners)
                                .foregroundStyle(heatmap
                                    ? Color.orange.opacity(min(0.72, 0.15 + Double(visit.sessions) * 0.08))
                                    : Color.green.opacity(0.30))

                        }
                        if let recent = history.workouts.first {
                            ForEach(recent.segments) { segment in
                                if segment.coordinates.count > 1 {
                                    MapPolyline(coordinates: segment.coordinates).stroke(Theme.accent, lineWidth: 4)
                                }
                            }
                        }
                    }.frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 20))
                    .mapControls { MapCompass(); MapScaleView() }
                    HStack {
                        Label(heatmap ? "More visits = stronger color" : "Recorded GPS cells", systemImage: "square.grid.3x3.fill")
                        Spacer()
                        Button("Fit map") { camera = .automatic }
                    }.font(.caption)
                    if visits.count > 400 { Text("Map shows the 400 most recently visited cells; statistics include all cells.").font(.caption).foregroundStyle(.secondary) }
                }
                let recent = visits.filter { HistoryPeriod.week.includes($0.firstSeen) }.count
                HStack(spacing: 10) {
                    MetricCard(title: "Areas explored", value: visits.count.formatted(), unit: "GPS cells", icon: "map")
                    MetricCard(title: "New this week", value: recent.formatted(), unit: "areas", icon: "sparkle")
                }
                let level = visits.count / 10 + 1
                VStack(alignment: .leading, spacing: 12) {
                    Label("Trailblazer · Level \(level)", systemImage: "flag.fill").font(.title3.bold())
                    ProgressView(value: Double(visits.count % 10), total: 10).tint(Theme.mint)
                    Text("\(10 - visits.count % 10) more areas to reach Level \(level + 1)").font(.subheadline)
                }
                .foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 20))
                Text("Cells represent recorded locations, not ownership or guaranteed street coverage. Explore safely on accessible paths. Map imagery may need internet; your coverage is calculated locally.")
                    .font(.caption).foregroundStyle(.secondary)
                StorageStatus()
            }.padding(20)
        }.background(Theme.background).navigationTitle("Explore")
        .onAppear { refresh() }
        .onChange(of: history.revision) { _, _ in refresh() }
        .onChange(of: history.workoutRevision) { _, _ in refresh() }
    }

    private func refresh() { visits = history.exploration }
}

@MainActor
struct ChallengesView: View {
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("stepGoal") private var goal = 8000
    @AppStorage("stride.joinedWeek") private var joinedWeek = 0.0
    @State private var selectedBadge: Engagement.Badge?
    let showPlans: () -> Void

    private var days: [Date: Int] { Engagement.dailySteps(history.archive, todaySteps: motion.steps) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                let streak = Engagement.streaks(days, goal: goal, recoveryDays: life.state.recoveryDays)
                let badges = Engagement.badges(workouts: history.workouts,
                    cells: history.exploration.count, longest: streak.longest,
                    maxSteps: days.values.max() ?? 0)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Goal streak", systemImage: "flame.fill").foregroundStyle(Theme.mint)
                    Text("\(streak.current) days").font(.system(size: 38, weight: .bold)).foregroundStyle(.white)
                    HStack {
                        Text("Best: \(streak.longest) days")
                        Spacer()
                        Text("\(badges.filter(\.earned).count) / \(badges.count) badges")
                    }.font(.subheadline).foregroundStyle(Theme.heroText)
                }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22))
                weeklyChallenge
                NavigationLink { AdventuresView(initialSection: .journeys) } label: {
                    HStack {
                        Label("Virtual journeys", systemImage: "flag.checkered").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
                NavigationLink { AdventuresView(initialSection: .records) } label: {
                    HStack {
                        Label("Personal records", systemImage: "trophy.fill").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
                SectionTitle(title: "Achievements")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 10)], spacing: 10) {
                    ForEach(badges) { badge in
                        Button { selectedBadge = badge } label: {
                            VStack(spacing: 6) {
                                Image(systemName: badge.symbol).font(.title2)
                                    .foregroundStyle(badge.earned ? Theme.accent : Color.secondary)
                                Text(badge.name).font(.subheadline.bold())
                                Text(badge.requirement).font(.caption2).foregroundStyle(.secondary)
                                Text(badge.earned ? "Earned" : "Not yet").font(.caption2.weight(.medium))
                            }.multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 108)
                                .padding(10).background(Theme.card, in: RoundedRectangle(cornerRadius: 15))
                        }.buttonStyle(.plain)
                    }
                }
                Text("Streaks are based on the current goal and available daily readings. Missing days don't count.")
                    .font(.caption).foregroundStyle(.secondary)
                if membership.cloudReady {
                    NavigationLink { PrivateGroupsView() } label: {
                        Label("Friends & private groups", systemImage: "person.2.fill")
                    }.buttonStyle(PrimaryButtonStyle())
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Friends & private groups", systemImage: "person.2.fill").font(.headline)
                        Text("Optional Plus group challenges. Share a weekly step total, never your live location.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Connect Plus", action: showPlans).buttonStyle(.borderedProminent)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                }
            }.padding(20)
        }.background(Theme.background).navigationTitle("Challenges")
            .sheet(item: $selectedBadge) { badge in AchievementCelebration(badge: badge) }
    }

    private var weeklyChallenge: some View {
        let start = Engagement.weekStart().timeIntervalSinceReferenceDate
        let joined = joinedWeek == start
        let total = Engagement.sharedWeekSteps(days)
        let target = max(1, goal) * 7
        return VStack(alignment: .leading, spacing: 10) {
            Text("Weekly mission").font(.headline)
            Text("Reach \(target.formatted()) steps").font(.subheadline)
            ProgressView(value: Double(min(total, target)), total: Double(target)).tint(Theme.accent)
            Text("\(total.formatted()) / \(target.formatted()) steps").font(.caption).foregroundStyle(.secondary)
            Button(joined ? "Leave this week's mission" : "Join weekly mission") {
                joinedWeek = joined ? 0 : start
            }.buttonStyle(.borderedProminent)
            Text("Week begins Monday UTC. Joining is optional and local; progress is calculated from your recorded steps.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

@MainActor
struct InsightsView: View {
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var period: HistoryPeriod = .week
    @State private var aiText: String?
    @State private var generating = false
    let showPlans: () -> Void

    private struct InsightDay: Identifiable {
        let date: Date
        let steps: Int
        var id: Date { date }
    }
    private var days: [InsightDay] {
        Engagement.dailySteps(history.archive, todaySteps: motion.steps)
            .filter { period.includes($0.key) }
            .map { InsightDay(date: $0.key, steps: $0.value) }
            .sorted { $0.date < $1.date }
    }
    private var workoutCount: Int { history.workouts.filter { period.includes($0.startedAt) }.count }
    private var meters: Double { history.workouts.filter { period.includes($0.startedAt) }.reduce(0) { $0 + $1.distanceMeters } }
    private var average: Int? { days.isEmpty ? nil : Int(days.map { Double($0.steps) }.reduce(0, +) / Double(days.count)) }
    private var facts: String {
        "Range: \(period.label). Days with readings: \(days.count). Average steps: \(average.map { String($0) } ?? "unavailable"). Recorded activities: \(workoutCount). Recorded distance: \(unit.distance(meters)) \(unit.short)."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                SectionTitle(title: "Your insights", subtitle: "See your progress from recorded activity.")
                Picker("Time range", selection: $period) {
                    Text("7 days").tag(HistoryPeriod.week)
                    Text("30 days · Plus").tag(HistoryPeriod.month)
                }.pickerStyle(.segmented)
                .onChange(of: period) { _, value in
                    aiText = nil
                    if value == .month && !membership.isPremium { period = .week; showPlans() }
                }
                .onChange(of: membership.isPremium) { _, active in if !active { period = .week; aiText = nil } }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Average daily steps").font(.subheadline).foregroundStyle(.secondary)
                    Text(Display.count(average)).font(.system(size: 36, weight: .bold))
                    if !days.isEmpty {
                        Chart {
                            ForEach(days) { entry in
                                BarMark(x: .value("Day", entry.date, unit: .day), y: .value("Steps", entry.steps))
                                    .foregroundStyle(Theme.accent).cornerRadius(3)
                            }
                        }.frame(height: 180)
                    }
                    Text("Calculated from \(days.count) days with recorded readings.").font(.caption).foregroundStyle(.secondary)
                }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 10) {
                    MetricCard(title: "Activities", value: workoutCount.formatted(), unit: period.label, icon: "figure.walk")
                    MetricCard(title: "Distance", value: unit.distance(meters), unit: unit.short, icon: "location")
                }
                if membership.isPremium {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Local activity report", systemImage: "sparkles").font(.headline)
                        Text(facts).font(.subheadline)
                        if let aiText { Text(aiText).font(.subheadline).textSelection(.enabled) }
                        Button(generating ? "Generating…" : "Generate on-device AI summary") {
                            let input = facts
                            let requestPeriod = period
                            Task {
                                generating = true
                                let generated = await localSummary(input)
                                if membership.isPremium && requestPeriod == period { aiText = generated }
                                generating = false
                            }
                        }.buttonStyle(.borderedProminent).disabled(generating || days.isEmpty)
                        Text("Requires an available Apple Intelligence model. Only aggregate statistics are passed to the on-device model. AI output may be inaccurate; this is not health advice.")
                            .font(.caption).foregroundStyle(.secondary)
                        ShareLink(item: facts) { Label("Share activity report", systemImage: "square.and.arrow.up") }
                    }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                } else {
                    Button("Unlock monthly reports & AI", action: showPlans).buttonStyle(PrimaryButtonStyle())
                }
            }.padding(20)
        }.background(Theme.background).navigationTitle("Insights")
    }

    private func localSummary(_ input: String) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                do {
                    let session = LanguageModelSession(instructions: "Summarize the supplied activity statistics in two factual sentences. Do not invent measurements, give medical or fitness prescriptions, or recommend dieting.")
                    return try await session.respond(to: input).content
                } catch { return "On-device AI could not generate a summary. Your measured report is above." }
            }
        }
        #endif
        return "On-device AI is not available on this device. Your measured report is above."
    }
}

@MainActor
struct RouteReplayView: View {
    let workout: Workout
    @State private var progress = 0.0
    @State private var playing = false
    private let clock = Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()

    var body: some View {
        let total = workout.routePointCount
        let displayed = total == 0 ? 0 : max(1, Int((Double(total) * progress).rounded(.up)))
        let segments = visibleSegments(count: displayed)
        VStack(alignment: .leading, spacing: 16) {
            if total == 0 {
                ContentUnavailableView("No route to replay", systemImage: "map")
            } else {
                Map(initialPosition: .automatic) {
                    ForEach(workout.segments) { segment in
                        if segment.points.count > 1 { MapPolyline(coordinates: segment.coordinates).stroke(.gray.opacity(0.5), lineWidth: 3) }
                    }
                    ForEach(segments) { segment in
                        if segment.points.count > 1 { MapPolyline(coordinates: segment.coordinates).stroke(Theme.accent, lineWidth: 6) }
                    }
                    if let point = segments.last?.points.last {
                        Marker("Replay position", systemImage: "location.fill", coordinate: point.coordinate).tint(Theme.accent)
                    }
                }.frame(height: 330).clipShape(RoundedRectangle(cornerRadius: 20))
                HStack {
                    Text("Route progress").font(.headline)
                    Spacer()
                    Text("\(Int(progress * 100))%").monospacedDigit()
                }
                Slider(value: $progress, in: 0...1).accessibilityLabel("Recorded point progress")
                HStack {
                    Button { progress = 0; playing = false } label: { Label("Restart", systemImage: "backward.end") }
                        .buttonStyle(.bordered)
                    Button {
                        if progress >= 1 { progress = 0 }
                        playing.toggle()
                    } label: { Label(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") }
                        .buttonStyle(.borderedProminent)
                }
                Text("\(displayed) of \(total) recorded fixes. Replay follows saved GPS points rather than a real-time reconstruction; pauses remain separate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(20).background(Theme.background).navigationTitle("Route replay")
        .onReceive(clock) { _ in
            if playing {
                progress = min(1, progress + 0.008)
                if progress >= 1 { playing = false }
            }
        }.onDisappear { playing = false }
    }

    private func visibleSegments(count: Int) -> [RouteSegment] {
        var remaining = count
        var result: [RouteSegment] = []
        for segment in workout.segments where remaining > 0 {
            let points = Array(segment.points.prefix(remaining))
            if !points.isEmpty { result.append(RouteSegment(id: segment.id, points: points)) }
            remaining -= points.count
        }
        return result
    }
}
