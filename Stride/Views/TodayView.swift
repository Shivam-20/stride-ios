import SwiftUI
import CoreMotion
import UIKit
import Combine

@MainActor
struct TodayView: View {
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var tracker: WalkTracker
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("stepGoal") private var goal = 8000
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
                Button(action: startTracking) {
                    Label(tracker.mode == .idle ? "Start activity" : "Return to activity", systemImage: "location.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                HStack(spacing: 10) {
                    Button(action: showExplore) {
                        MetricCard(title: "Areas explored", value: history.exploration.count.formatted(), unit: "GPS cells", icon: "map.fill")
                    }.buttonStyle(.plain)
                    Button(action: showChallenges) {
                        MetricCard(title: "Goal streak", value: Engagement.streaks(Engagement.dailySteps(history.archive, todaySteps: motion.steps), goal: goal).current.formatted(), unit: "days", icon: "flame.fill")
                    }.buttonStyle(.plain)
                }
                NavigationLink { InsightsView(showPlans: showPlans) } label: {
                    Label("View activity insights", systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text("This week").font(.headline)
                        Spacer()
                        Text("Steps / day").font(.caption).foregroundStyle(.secondary)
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

                HStack(spacing: 10) {
                    MetricCard(title: "Floors climbed", value: Display.count(motion.floors), unit: "floors", icon: "stairs")
                    MetricCard(title: "Activities", value: history.today.count.formatted(), unit: "today", icon: "figure.walk")
                }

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
        VStack(alignment: .leading, spacing: 6) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text("Make today count.")
                .font(.system(size: 32, weight: .bold)).tracking(-1.3)
                .minimumScaleFactor(0.7)
            Text("Every step is progress.").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var stepHero: some View {
        let progress = min(1, Double(motion.steps ?? 0) / Double(max(goal, 1)))
        let activeTime = history.today.reduce(0) { $0 + $1.duration }
        return VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("Daily steps").font(.subheadline.weight(.semibold))
                Spacer()
                Label("Goal " + goal.formatted(), systemImage: "target").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Theme.heroText)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    stepCount
                    Spacer(minLength: 0)
                    progressRing(progress)
                }
                VStack(alignment: .leading, spacing: 12) { stepCount; progressRing(progress) }
            }
            Divider().overlay(.white.opacity(0.13))
            HStack(spacing: 14) {
                heroMetric(icon: "location", value: motion.distanceMeters.map { unit.distance($0) + " " + unit.short } ?? "—", label: "Daily distance")
                Spacer(minLength: 0)
                heroMetric(icon: "timer", value: activeTime == 0 ? "0 min" : "\(Int(activeTime / 60)) min", label: "Active time")
            }
        }
        .foregroundStyle(.white)
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.hero, Theme.heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private var stepCount: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Display.count(motion.steps))
                .font(.system(size: 47, weight: .bold)).tracking(-2)
                .monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
            Text(motion.steps.map { $0 >= goal ? "Goal reached!" : "\(max(goal - $0, 0).formatted()) steps to goal" } ?? "Enable Motion to see steps")
                .font(.caption).foregroundStyle(Theme.heroText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func progressRing(_ progress: Double) -> some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(0.16), lineWidth: 10)
            Circle().inset(by: 5).trim(from: 0, to: progress)
                .stroke(Theme.mint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(motion.steps == nil ? "—" : "\(Int(progress * 100))%").font(.system(size: 25, weight: .bold))
                Text("complete").font(.caption2)
            }.foregroundStyle(Theme.mint)
        }.frame(width: 104, height: 104)
    }

    private func heroMetric(icon: String, value: String, label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.headline).foregroundStyle(Theme.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text(value).font(.headline).minimumScaleFactor(0.65).lineLimit(1)
                Text(label).font(.caption2).foregroundStyle(Theme.heroText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
