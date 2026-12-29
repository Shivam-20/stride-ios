import SwiftUI
import CoreMotion
import UIKit
import Combine

@MainActor
struct TodayView: View {
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var tracker: WalkTracker
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("stepGoal") private var goal = 8000
    @AppStorage(DashboardLayout.key) private var dashboard = DashboardLayout.defaultValue
    @EnvironmentObject private var suggestions: WalkSuggestionStore
    @AppStorage("automaticPause") private var autoPause = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @Environment(\.openURL) private var openURL
    let showExplore: () -> Void
    let showChallenges: () -> Void
    let startTracking: () -> Void
    let showHistory: () -> Void
    let showPlans: () -> Void
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                header
                stepHero
                if motion.authorization != .authorized || motion.message != nil { accessCard }
                if suggestions.suggested && tracker.mode == .idle { suggestionCard }
                Button(action: startTracking) {
                    Label(tracker.mode == .idle ? "Start activity" : "Return to activity", systemImage: "location.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                NavigationLink { LifeView() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "tree.fill").font(.title2).foregroundStyle(Theme.mint)
                            .frame(width: 50, height: 50).background(Theme.heroEnd, in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Stride Life").font(.headline).foregroundStyle(.white)
                            Text("Your village, memories and next adventure").font(.caption).foregroundStyle(Theme.heroText)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Theme.mint)
                    }.padding(15).background(Theme.hero, in: RoundedRectangle(cornerRadius: 20))
                }.buttonStyle(.plain)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(DashboardLayout(dashboard).visible) { metric in
                        dashboardCard(metric)
                    }
                }
                NavigationLink { AdventuresView() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "map.fill").font(.title2).foregroundStyle(Theme.mint)
                            .frame(width: 45, height: 45).background(Theme.heroEnd, in: RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Stride Adventures").font(.headline).foregroundStyle(.white)
                            Text("Explore, travel and grow your world").font(.caption).foregroundStyle(Theme.heroText)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.mint)
                    }.padding(15).background(Theme.hero, in: RoundedRectangle(cornerRadius: 19))
                }.buttonStyle(.plain)
                NavigationLink { InsightsView(showPlans: showPlans) } label: {
                    Label("View activity insights", systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text("This week").font(.headline)
                        Spacer()
                        NavigationLink("Goal settings") { GoalSettingsView() }.font(.caption.weight(.medium))
                    }
                    WeekChart(readings: motion.week, goal: goal)
                    if !motion.week.isEmpty {
                        let known = motion.week.compactMap(\.steps)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Daily average").font(.caption).foregroundStyle(.secondary)
                                Text(known.isEmpty ? "—" : (known.reduce(0, +) / known.count).formatted()).font(.headline)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("Goal reached").font(.caption).foregroundStyle(.secondary)
                                Text("\(known.filter { $0 >= goal }.count) / 7 days").font(.headline)
                            }
                        }
                    }
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))

                if let recent = history.workouts.first {
                    HStack {
                        Text("Recent activity").font(.headline)
                        Spacer()
                        Button("View all", action: showHistory).font(.subheadline.weight(.semibold))
                    }
                    NavigationLink {
                        WorkoutDetailView(workout: recent)
                    } label: {
                        HStack(spacing: 12) {
                            RouteThumbnail(segments: recent.segments).frame(width: 62, height: 62)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recent.activityKind.label).font(.subheadline.bold()).foregroundStyle(.primary)
                                Text(recent.startedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("\(Display.duration(recent.duration)) · \(Display.count(recent.steps)) steps")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(unit.distance(recent.distanceMeters) + " " + unit.short)
                                .font(.subheadline.bold()).foregroundStyle(.primary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
                    }
                    .buttonStyle(.plain)
                }

                membershipBanner
                StorageStatus()
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(clock) { _ in motion.checkForNewDay() }
        .refreshable { motion.refreshIfAllowed() }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("Make today count.")
                    .font(.system(size: 32, weight: .bold)).tracking(-1.3).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            NavigationLink { DashboardSettingsView() } label: {
                Image(systemName: "slider.horizontal.3").font(.headline)
                    .frame(width: 44, height: 44).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }.accessibilityLabel("Customize dashboard")
        }
    }

    private var stepHero: some View {
        let progress = min(1, Double(motion.steps ?? 0) / Double(max(goal, 1)))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Daily steps").font(.headline)
                Spacer()
                Text(motion.steps == nil ? "—" : "\(Int(progress * 100))%").font(.headline).foregroundStyle(Theme.mint)
            }
            ZStack {
                Circle().strokeBorder(.white.opacity(0.16), lineWidth: 11)
                Circle().inset(by: 5.5).trim(from: 0, to: progress)
                    .stroke(Theme.mint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: progress)
                VStack(spacing: 5) {
                    Text(Display.count(motion.steps)).font(.system(size: 37, weight: .bold, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.45).lineLimit(1)
                    Text("of \(goal.formatted()) steps").font(.caption).foregroundStyle(Theme.heroText)
                }.padding(15)
            }.frame(width: 164, height: 164).frame(maxWidth: .infinity)
            HStack {
                Text(motion.steps.map { $0 >= goal ? "Goal reached!" : "\(max(goal - $0, 0).formatted()) steps to goal" } ?? "Enable Motion to see steps")
                    .font(.subheadline).foregroundStyle(Theme.heroText)
                Spacer(minLength: 0)
                NavigationLink { GoalSettingsView() } label: { Image(systemName: "target").foregroundStyle(Theme.mint).frame(width: 44, height: 44) }
                    .accessibilityLabel("Edit step goal")
            }
        }.foregroundStyle(.white).padding(19).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Theme.hero, Theme.heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24))
    }

    @ViewBuilder
    private func dashboardCard(_ metric: DashboardMetric) -> some View {
        switch metric {
        case .distance:
            MetricCard(title: "Distance", value: motion.distanceMeters.map { unit.distance($0) } ?? "—", unit: unit.short, icon: "location")
        case .activeTime:
            MetricCard(title: "Active time", value: Int(history.today.reduce(0) { $0 + $1.duration } / 60).formatted(), unit: "min recorded", icon: "timer")
        case .streak:
            Button(action: showChallenges) {
                MetricCard(title: "Goal streak", value: Engagement.streaks(Engagement.dailySteps(history.archive, todaySteps: motion.steps), goal: goal, recoveryDays: life.state.recoveryDays).current.formatted(), unit: "days", icon: "flame.fill")
            }.buttonStyle(.plain)
        case .explored:
            Button(action: showExplore) { MetricCard(title: "Areas explored", value: history.exploration.count.formatted(), unit: "GPS cells", icon: "map.fill") }.buttonStyle(.plain)
        case .floors:
            MetricCard(title: "Floors climbed", value: Display.count(motion.floors), unit: "floors", icon: "stairs")
        case .activities:
            MetricCard(title: "Activities", value: history.today.count.formatted(), unit: "today", icon: "figure.walk")
        }
    }

    private var suggestionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Going for a walk?", systemImage: "figure.walk.motion").font(.headline)
            Text("Stride detected sustained walking. Start a GPS activity if you want to save your route.").font(.subheadline).foregroundStyle(.secondary)
            Button("Start recording") { suggestions.dismissSuggestion(); tracker.start(kind: .walk, autoPause: autoPause); startTracking() }.buttonStyle(PrimaryButtonStyle())
            Button("Not now") { suggestions.dismissSuggestion() }.font(.subheadline)
        }.padding(15).background(Theme.card, in: RoundedRectangle(cornerRadius: 17))
    }

    private var membershipBanner: some View {
        HStack(spacing: 11) {
            Image(systemName: membership.cloudActive ? "checkmark.icloud" : "icloud")
                .font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 42, height: 42)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(membership.cloudActive ? "Cloud backup enabled" : "Keep your progress, even on a new phone.")
                    .font(.subheadline.weight(.semibold))
                Text(membership.cloudActive ? membership.syncMessage : "Cloud backup with Stride Plus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(membership.cloudActive ? "Sync now" : "See Plus") {
                if membership.cloudActive { membership.scheduleSync(immediate: true) }
                else { showPlans() }
            }
            .font(.caption.bold())
            .padding(9)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
            .disabled(membership.syncing)
        }
        .padding(13)
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 17))
    }

    private var accessCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Motion and Fitness", systemImage: "iphone.radiowaves.left.and.right")
                .font(.headline)
            Text(motion.message ?? (motion.loading ? "Waiting for step data…" : "Allow Motion access to count your daily steps."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if motion.isAvailable {
                if motion.authorization == .denied || motion.authorization == .restricted {
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }.font(.subheadline.bold())
                } else {
                    Button(motion.authorization == .authorized ? "Refresh steps" : "Enable step counting") {
                        motion.requestAccess()
                    }
                    .disabled(motion.loading)
                    .font(.subheadline.bold())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct WeekChart: View {
    let readings: [DailyReading]
    let goal: Int

    var body: some View {
        if readings.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "chart.bar").font(.title2).foregroundStyle(.secondary)
                Text("Enable Motion to see your weekly activity.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 130)
        } else {
            let maximum = max(goal, readings.compactMap(\.steps).max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(readings) { day in
                    VStack(spacing: 7) {
                        Text(day.steps.map { $0.formatted(.number.notation(.compactName)) } ?? "—")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Theme.accent.opacity(0.10))
                                .frame(height: 58)
                            if let steps = day.steps {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Calendar.current.isDateInToday(day.date) ? Theme.accent : Theme.accent.opacity(0.47))
                                    .frame(height: max(3, 58 * Double(steps) / Double(maximum)))
                            }
                        }
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted)), \(Display.count(day.steps)) steps")
                }
            }
        }
    }
}
