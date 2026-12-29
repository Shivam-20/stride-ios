import SwiftUI
import MapKit
import PhotosUI
import UIKit
import Combine

enum LifeSection: String, CaseIterable, Identifiable {
    case world, memories, coach, explore, passport
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .world: return "tree.fill"
        case .memories: return "photo.on.rectangle"
        case .coach: return "heart.text.clipboard"
        case .explore: return "safari"
        case .passport: return "medal.fill"
        }
    }
}

@MainActor
struct LifeView: View {
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var adventures: AdventureStore
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("stepGoal") private var goal = 8000
    @State private var section: LifeSection
    @State private var showPlans = false
    @State private var now = Date()
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    init(initialSection: LifeSection = .world) { _section = State(initialValue: initialSection) }

    var body: some View {
        let archive = history.adventureData
        let days = Engagement.dailySteps(history.archive, todaySteps: motion.steps, now: now)
        let streak = Engagement.streaks(days, goal: goal, now: now, recoveryDays: life.state.recoveryDays)
        let summary = AdventureRules.summarize(archive.activities, dailySteps: days, bestStreak: streak.longest, now: now)
        let retained = LifeArchiveData.retained(history.workouts, activities: summary.activities)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = life.error ?? adventures.error ?? history.error {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(error, systemImage: "exclamationmark.triangle").font(.footnote)
                        Button("Dismiss") { life.clearError(); adventures.clearError() }.font(.caption)
                    }.lifeCard()
                }
                switch section {
                case .world: LifeWorldView(summary: summary, showPlans: { showPlans = true })
                case .memories: LifeMemoriesView(workouts: retained, activities: summary.activities, now: now)
                case .coach: LifeCoachView(days: days, summary: summary, streak: streak.current, now: now, showPlans: { showPlans = true })
                case .explore: LifeExploreView(workouts: retained, visits: archive.coverage, now: now)
                case .passport: LifePassportView(summary: summary, now: now)
                }
            }.padding(16)
        }
        .background(Theme.background)
        .navigationTitle("stride. LIFE")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showPlans = true } label: {
                    Label(membership.isPremium ? "Plus" : "Free", systemImage: "sparkles").font(.caption.bold())
                        .padding(8).background(Theme.soft, in: Capsule())
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 2) {
                ForEach(LifeSection.allCases) { tab in
                    Button { section = tab; now = Date() } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.symbol).font(.system(size: 19))
                            Text(tab.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(tab == section ? Theme.accent : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(tab == section ? Theme.soft : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == section ? .isSelected : [])
                }
            }.padding(7).background(Theme.card)
        }
        .sheet(isPresented: $showPlans) { NavigationStack { PlansView() } }
        .onReceive(clock) { now = $0; motion.checkForNewDay() }
        .onChange(of: history.workoutRevision) { _, _ in now = Date() }
    }
}

private extension View {
    func lifeCard() -> some View {
        padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct LifeHero<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [Theme.hero, Theme.heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22))
    }
}

@MainActor
private struct LifeWorldView: View {
    let summary: AdventureRules.Summary
    let showPlans: () -> Void
    @EnvironmentObject private var adventures: AdventureStore
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var history: WorkoutStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var selected: GardenDecoration = .cottage
    @State private var removeIndex: Int?

    private var earned: Int { summary.earnedLeaves }
    private var available: Int { adventures.state.availableLeaves(earned: earned) }
    private var canEdit: Bool { history.canSync && !adventures.unavailable && !life.unavailable }
    var body: some View {
        SectionTitle(title: "My walking world", subtitle: "Every recorded kilometre grows Greenhaven.")
        VStack(alignment: .leading, spacing: 0) {
            VillageScene(plots: adventures.state.plots, season: life.state.season)
                .frame(height: 240)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Greenhaven").font(.headline)
                        Text("Level \(LifeRules.villageLevel(meters: summary.totalMeters))").font(.caption.bold())
                    }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding(10)
                }
                .overlay(alignment: .topTrailing) {
                    Label(available.formatted(), systemImage: "leaf.fill").font(.headline)
                        .padding(10).background(.regularMaterial, in: Capsule()).padding(10)
                }
        }.clipShape(RoundedRectangle(cornerRadius: 20))
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(title: "Village growth", subtitle: "Level up every 20 km of retained activity.")
                Text("\(Int(LifeRules.villageProgress(meters: summary.totalMeters) * 100))%").font(.headline)
            }
            ProgressView(value: LifeRules.villageProgress(meters: summary.totalMeters)).tint(Theme.accent)
            HStack {
                Text("\(unit.distance(summary.totalMeters, precision: 1)) \(unit.short) lifetime").font(.caption)
                Spacer()
                Menu {
                    ForEach(LifeSeason.allCases) { season in Button(season.title) { life.setSeason(season) } }
                } label: { Label(life.state.season.title, systemImage: "leaf").font(.caption.bold()) }.disabled(!canEdit)
            }
        }.lifeCard()
        SectionTitle(title: "Build your village", subtitle: "Ten leaves per cumulative recorded kilometre.")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(GardenDecoration.allCases) { item in
                Button { selected = item } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.lifeArt).font(.system(size: 30))
                        Text(item.title).font(.caption.bold()).foregroundStyle(.primary).lineLimit(2)
                        Text(item.requiresPlus && !membership.isPremium ? "✦ Plus" : "\(item.cost) leaves")
                            .font(.caption2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 95, alignment: .leading).padding(8)
                        .background(selected == item ? Theme.soft : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected == item ? Theme.accent : .clear, lineWidth: 1.5))
                }.buttonStyle(.plain).accessibilityAddTraits(selected == item ? .isSelected : [])
            }
        }
        if selected.requiresPlus && !membership.isPremium {
            Button("Explore Plus") { showPlans() }.buttonStyle(PrimaryButtonStyle())
        } else {
            Button("Build \(selected.title) · \(selected.cost) leaves") {
                adventures.place(selected, earned: earned, plus: membership.isPremium)
            }.buttonStyle(PrimaryButtonStyle())
                .disabled(!canEdit || available < selected.cost || !adventures.state.canPlace(plus: membership.isPremium))
        }
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Your village", subtitle: "\(adventures.state.filledPlots) built · \(membership.isPremium ? 12 : 6) available spaces with your plan")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(0..<max(adventures.state.plots.count, membership.isPremium ? 12 : 6), id: \.self) { index in
                    let item = adventures.state.plots.indices.contains(index) ? adventures.state.plots[index] : nil
                    Button { if item != nil { removeIndex = index } } label: {
                        VStack(spacing: 4) {
                            Text(item?.lifeArt ?? (index >= 6 && !membership.isPremium ? "🔒" : "·")).font(.title2)
                            Text(item?.title ?? "Empty").font(.caption2).lineLimit(2)
                        }.frame(maxWidth: .infinity, minHeight: 64)
                            .background(Theme.soft, in: RoundedRectangle(cornerRadius: 11))
                    }.buttonStyle(.plain).disabled(item == nil || !canEdit)
                    .accessibilityLabel(item.map { "Remove \($0.title), space \(index + 1)" } ?? "Empty space \(index + 1)")
                }
            }
            if adventures.state.unfundedLeaves(earned: earned) > 0 {
                Text("Removed activity reduced earnings. Existing decorations stay; future leaves cover the shortfall.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Leaves are fictional. Plus unlocks more building spaces and companions; existing placements stay if a subscription ends.").font(.caption).foregroundStyle(.secondary)
        }.lifeCard()
        NavigationLink { AdventuresView(initialSection: .journeys) } label: { Label("Virtual journeys", systemImage: "flag.checkered").font(.subheadline.bold()) }
        .confirmationDialog("Remove decoration?", isPresented: Binding(get: { removeIndex != nil }, set: { if !$0 { removeIndex = nil } }), titleVisibility: .visible) {
            Button("Remove and release leaves", role: .destructive) {
                if let index = removeIndex, canEdit { adventures.remove(at: index) }
                removeIndex = nil
            }
        }
    }
}

private extension GardenDecoration {
    var lifeArt: String {
        switch self {
        case .oak: return "🌳"
        case .flowers: return "🌷"
        case .pond: return "🪷"
        case .bench: return "🪑"
        case .cottage: return "🏡"
        case .pine: return "🌲"
        case .bridge: return "🌉"
        case .fox: return "🦊"
        case .windmill: return "🏛️"
        case .lantern: return "🏮"
        }
    }
}

/// Original isometric tile illustration. No scenery or buildings are unlocked
/// unless the user has actually placed them using earned leaves.
private struct VillageScene: View {
    let plots: [GardenDecoration?]
    let season: LifeSeason
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let tileW = min(w / 10.6, h / 6.4)
            let tileH = tileW * 0.48
            let center = CGPoint(x: w / 2, y: h * 0.28)
            let grass: Color = season == .winter ? Color(red: 0.80, green: 0.91, blue: 0.88) :
                season == .autumn ? Color(red: 0.65, green: 0.67, blue: 0.36) : Color(red: 0.54, green: 0.71, blue: 0.35)
            let pathColor = Color(red: 0.84, green: 0.75, blue: 0.56)
            func p(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: center.x + CGFloat(x-y)*tileW, y: center.y + CGFloat(x+y)*tileH) }
            for diagonal in 0...8 {
                for x in 0..<5 {
                    let y = diagonal - x
                    guard (0..<5).contains(y) else { continue }
                    let a = p(x,y), b = p(x+1,y), c = p(x+1,y+1), d = p(x,y+1)
                    var tile = Path(); tile.addLines([a,b,c,d,a])
                    let isPath = x == 2 || y == 2
                    context.fill(tile, with: .color(isPath ? pathColor : grass.opacity((x+y)%2 == 0 ? 0.94 : 0.78)))
                    context.stroke(tile, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
                }
            }
            let locations = [(0,0),(1,0),(3,0),(0,1),(1,1),(3,1),(4,1),(0,3),(1,3),(3,3),(4,3),(2,4)]
            for index in plots.indices.prefix(locations.count) {
                guard let item = plots[index] else { continue }
                let (x,y) = locations[index]
                var point = p(x,y); point.y += tileH
                var shadow = Path(); shadow.addEllipse(in: CGRect(x: point.x-16, y: point.y-5, width: 32, height: 9))
                context.fill(shadow, with: .color(.black.opacity(0.12)))
                context.draw(Text(item.lifeArt).font(.system(size: min(32, tileW*0.85))), at: CGPoint(x: point.x, y: point.y-10))
            }
        }
        .background(season == .winter ? Color(red: 0.70, green: 0.84, blue: 0.88) :
            Color(red: 0.82, green: 0.90, blue: 0.72))
        .accessibilityLabel("Illustrated village with \(plots.compactMap { $0 }.count) placed decorations, \(season.title)")
    }
}

@MainActor
private struct LifeMemoriesView: View {
    let workouts: [Workout]
    let activities: [AdventureActivity]
    let now: Date
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var membership: MembershipStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var monthOffset = 0
    @State private var photosOnly = false
    @State private var share: LifeSharePayload?
    private var month: DateInterval {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .month, value: monthOffset, to: now) ?? now
        return calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
    }
    var body: some View {
        let recap = LifeRules.recap(activities, interval: month, now: now)
        let visible = workouts.filter { $0.startedAt >= month.start && $0.startedAt < month.end && (!photosOnly || life.photoIDs.contains($0.id)) }
        SectionTitle(title: "Walking memories", subtitle: "Your story, one saved activity at a time.")
        LifeHero {
            HStack {
                Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                Spacer()
                Text(month.start.formatted(.dateTime.month(.wide).year())).font(.subheadline.bold())
                Spacer()
                Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }
                    .disabled(monthOffset == 0)
            }.buttonStyle(.plain)
            Text("\(unit.distance(recap.distanceMeters, precision: 1)) \(unit.short)")
                .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
            Text("Monthly recap").font(.subheadline).foregroundStyle(Theme.heroText)
            HStack(alignment: .top) {
                recapMetric(recap.count.formatted(), "Activities")
                recapMetric(Display.duration(recap.seconds), "Active")
                recapMetric(recap.areas.formatted(), "Areas")
            }
            if let longest = recap.longest {
                Text("Longest activity: \(unit.distance(longest)) \(unit.short)").font(.caption).foregroundStyle(Theme.heroText)
            }
            Button {
                share = LifeSharePayload.make(title: month.start.formatted(.dateTime.month(.wide).year()),
                    metric: "\(unit.distance(recap.distanceMeters, precision: 1)) \(unit.short)",
                    detail: "\(recap.count) activities · \(recap.areas) GPS areas")
            } label: { Label("Share monthly recap", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButtonStyle())
        }
        Picker("Memory filter", selection: $photosOnly) {
            Text("Timeline").tag(false); Text("Photos").tag(true)
        }.pickerStyle(.segmented)
        if visible.isEmpty {
            ContentUnavailableView(photosOnly ? "No photo memories" : "No saved activities", systemImage: photosOnly ? "photo" : "figure.walk",
                description: Text(photosOnly ? "Open a saved activity to attach a photo." : "Save a walk or run to start your timeline."))
                .lifeCard()
        } else {
            LazyVStack(spacing: 9) {
                ForEach(visible) { workout in
                    NavigationLink { LifeMemoryDetail(id: workout.id) } label: {
                        HStack(spacing: 11) {
                            if let image = life.photo(workout.id) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 70, height: 65).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                RouteThumbnail(segments: workout.segments).frame(width: 70, height: 65)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(workout.activityKind.label).font(.headline)
                                Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                Text("\(unit.distance(workout.distanceMeters)) \(unit.short) · \(Display.duration(workout.duration))").font(.caption.bold()).foregroundStyle(Theme.accent)
                            }
                            Spacer(minLength: 3)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.lifeCard()
                    }.buttonStyle(.plain)
                }
            }
        }
        Label(membership.cloudActive ? "Activity backup enabled; photos stay on this iPhone." : "Memories and photos stay on this iPhone. Plus can back up the activity archive with consent.",
              systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
        .sheet(item: $share) { LifeShareSheet(payload: $0) }
    }
    private func recapMetric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.headline).minimumScaleFactor(0.65).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(Theme.heroText)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct LifeMemoryDetail: View {
    let id: UUID
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var life: LifeStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var selection: PhotosPickerItem?
    @State private var photoError: String?
    @State private var share: LifeSharePayload?
    @State private var confirmRemove = false
    private var workout: Workout? {
        guard history.adventureData.activities.contains(where: { $0.id == id }) else { return nil }
        return history.workouts.first { $0.id == id }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let workout {
                    SectionTitle(title: workout.activityKind.label, subtitle: workout.startedAt.formatted(date: .long, time: .shortened))
                    RouteThumbnail(segments: workout.segments).frame(height: 180)
                    HStack {
                        MetricCard(title: "Distance", value: unit.distance(workout.distanceMeters), unit: unit.short, icon: "location")
                        MetricCard(title: "Active time", value: Display.duration(workout.duration), unit: "", icon: "timer")
                    }
                    if let steps = workout.steps { LabeledContent("Recorded workout steps", value: steps.formatted()).lifeCard() }
                    if let image = life.photo(id) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 16))
                        Button("Remove photo", role: .destructive) { confirmRemove = true }
                    }
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(life.photoIDs.contains(id) ? "Replace photo" : "Attach photo", systemImage: "photo.badge.plus")
                    }.buttonStyle(.borderedProminent).disabled(life.unavailable || !history.canSync)
                    if let photoError { Text(photoError).font(.footnote).foregroundStyle(.red) }
                    Button {
                        share = LifeSharePayload.make(title: workout.activityKind.label + " · " + workout.startedAt.formatted(date: .abbreviated, time: .omitted),
                            metric: "\(unit.distance(workout.distanceMeters)) \(unit.short)", detail: Display.duration(workout.duration))
                    } label: { Label("Share activity card", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButtonStyle())
                    Text("Share cards include summary statistics only, not photos or GPS coordinates.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ContentUnavailableView("Activity unavailable", systemImage: "clock.arrow.circlepath", description: Text("This activity may have been deleted."))
                }
            }.padding(16)
        }.background(Theme.background).navigationTitle("Memory").navigationBarTitleDisplayMode(.inline)
        .task(id: selection) {
            guard let item = selection else { return }
            do {
                guard let data = try await item.loadTransferable(type: Data.self), !Task.isCancelled else { return }
                let ids = Set(history.adventureData.activities.map(\.id))
                guard history.canSync else { throw LifeError.missingActivity }
                try life.attachPhoto(data, id: id, retainedIDs: ids)
                photoError = nil
            } catch { if !Task.isCancelled { photoError = error.localizedDescription } }
        }
        .confirmationDialog("Remove attached photo?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove photo", role: .destructive) { life.removePhoto(id) }
        }
        .sheet(item: $share) { LifeShareSheet(payload: $0) }
    }
}

private struct LifeSharePayload: Identifiable {
    let id = UUID()
    let image: UIImage
    @MainActor static func make(title: String, metric: String, detail: String) -> LifeSharePayload? {
        let card = VStack(alignment: .leading, spacing: 12) {
            Text("stride. LIFE").font(.headline).foregroundStyle(Theme.mint)
            Text(title).font(.title3)
            Text(metric).font(.system(size: 38, weight: .bold, design: .rounded)).minimumScaleFactor(0.5)
            Text(detail).font(.subheadline)
            Text("Every step has a story.").font(.caption).foregroundStyle(Theme.mint)
        }.padding(24).frame(width: 340, height: 240, alignment: .leading)
            .foregroundStyle(.white).background(Theme.hero)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.uiImage else { return nil }
        return LifeSharePayload(image: image)
    }
}
private struct LifeShareSheet: UIViewControllerRepresentable {
    let payload: LifeSharePayload
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [payload.image], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

@MainActor
private struct LifeCoachView: View {
    let days: [Date: Int]
    let summary: AdventureRules.Summary
    let streak: Int
    let now: Date
    let showPlans: () -> Void
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var history: WorkoutStore
    @AppStorage("stepGoal") private var goal = 8000
    private var recovery: Bool { life.state.recoveryDays.contains { Calendar.current.isDate($0, inSameDayAs: now) } }
    private var todaySteps: Int? { days[Calendar.current.startOfDay(for: now)] }
    var body: some View {
        let readings = LifeRules.weekReadings(days, now: now).map { DailyReading(date: $0.date, steps: $0.steps) }
        let known = readings.compactMap(\.steps)
        let target = GoalPreference.normalized(goal)
        SectionTitle(title: "Stride Coach", subtitle: "Steady progress at your own pace.")
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "Today's step goal")
            Text(todaySteps.map { $0.formatted() } ?? "—").font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
            Text("of \(target.formatted()) steps").font(.subheadline).foregroundStyle(.secondary)
            ProgressView(value: min(1, Double(todaySteps ?? 0) / Double(target))).tint(Theme.accent)
            if todaySteps == nil { Text("No daily step reading yet.").font(.caption).foregroundStyle(.secondary) }
            Stepper("Personal goal: \(target.formatted())", value: Binding(get: { target },
                set: { goal = GoalPreference.normalized($0) }), in: GoalPreference.limits, step: 500)
            Text("Choose a comfortable goal; change it whenever you need.").font(.caption).foregroundStyle(.secondary)
        }.lifeCard()
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "This week", subtitle: "Seven most recent days · missing readings shown as —")
            WeekChart(readings: readings, goal: target)
            if !known.isEmpty {
                let average = known.reduce(0.0) { $0 + Double($1) } / Double(known.count)
                Text("Average on \(known.count) measured days: \(average.formatted(.number.precision(.fractionLength(0)))) steps.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.lifeCard()
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "Recovery day", subtitle: "\(streak) goal days in your current streak.")
            Button(recovery ? "Cancel today's recovery" : "Take a recovery day") { life.toggleRecovery(now: Date()) }
                .buttonStyle(.borderedProminent).disabled(life.unavailable || !history.canSync)
            Text(recovery ? "Recovery selected. It preserves the streak but never adds a goal day." : "One day per rolling seven days can preserve your streak. Rest whenever you need, regardless of the streak.")
                .font(.caption).foregroundStyle(.secondary)
        }.lifeCard()
        VStack(alignment: .leading, spacing: 10) {
            if let challenge = life.state.challenge, challenge.isCurrent(now: now) {
                SectionTitle(title: challenge.adaptive ? "Adaptive challenge" : "Weekly challenge",
                    subtitle: challenge.adaptive ? "\(challenge.minutes) minutes of recorded walking on three days" : "Save three walks this week")
                let count = challenge.progress(summary.activities, now: now)
                ProgressView(value: Double(count), total: 3).tint(Theme.accent)
                Text(count == 3 ? "Challenge complete!" : "\(count) of 3 complete").font(.headline)
                Button("Leave challenge", role: .destructive) { life.leaveChallenge() }.font(.caption)
            } else {
                SectionTitle(title: membership.isPremium ? "Adaptive challenge" : "Weekly challenge",
                    subtitle: membership.isPremium ? "Based on your recent completed walks." : "Save three walks before the end of this week.")
                if membership.isPremium {
                    Text("Try \(LifeRules.suggestedMinutes(summary.activities, now: now)) minutes of comfortable walking on three days.").font(.subheadline)
                }
                Button("Join challenge") { life.join(activities: summary.activities, adaptive: membership.isPremium) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(life.unavailable || !history.canSync)
            }
            Text("Only walks started after joining count. Your challenge uses your local calendar.").font(.caption).foregroundStyle(.secondary)
            if !membership.isPremium {
                Button("Explore adaptive coaching with Plus", action: showPlans).font(.caption.bold())
            }
        }.lifeCard()
    }
}

@MainActor
private struct LifeExploreView: View {
    let workouts: [Workout]
    let visits: [ExploreVisit]
    let now: Date
    @EnvironmentObject private var life: LifeStore
    @EnvironmentObject private var history: WorkoutStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var heatmap = true
    @State private var showMap = false
    @State private var selected: UUID?
    @State private var camera: MapCameraPosition = .automatic
    private var routes: [LifeRoute] { LifeArchiveData.suggestedRoutes(workouts) }
    private var candidates: [ExploreCell] {
        guard let anchor = visits.first?.cell else { return [] }
        let visited = Set(visits.map(\.id))
        return [(-1,0),(1,0),(0,-1),(0,1)].compactMap { dr, dc in
            let lat = (Double(anchor.row + dr) + 0.5) * ExploreCell.size - 90
            let lon = (Double(anchor.column + dc) + 0.5) * ExploreCell.size - 180
            guard let cell = ExploreCell(latitude: lat, longitude: lon), !visited.contains(cell.id) else { return nil }
            return cell
        }
    }
    var body: some View {
        let suggestions = routes
        let chosen = suggestions.first { $0.id == selected } ?? suggestions.first
        let newAreas = visits.filter { HistoryPeriod.week.includes($0.firstSeen, now: now) }.count
        SectionTitle(title: "Explore nearby", subtitle: "Based on your last saved GPS area, not your live location.")
        if visits.isEmpty {
            ContentUnavailableView("Your map starts here", systemImage: "map", description: Text("Save a GPS activity to see explored places and nearby repeat walks.")).lifeCard()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("\(visits.count) explored areas", systemImage: "map.fill").font(.headline)
                    Spacer()
                    Toggle("Heatmap", isOn: $heatmap).labelsHidden()
                        .accessibilityLabel("Heatmap")
                }
                if showMap {
                    Map(position: $camera) {
                        ForEach(Array(visits.prefix(400))) { visit in
                            MapPolygon(coordinates: visit.cell.corners).foregroundStyle(cellColor(visit))
                        }
                        ForEach(candidates) { cell in
                            MapPolygon(coordinates: cell.corners).foregroundStyle(Color.orange.opacity(0.25))
                        }
                        if let chosen {
                            ForEach(chosen.workout.segments) { segment in
                                if segment.points.count > 1 { MapPolyline(coordinates: segment.coordinates).stroke(Theme.accent, lineWidth: 3) }
                            }
                        }
                    }.frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 15))
                        .mapControls { MapCompass(); MapScaleView() }
                } else {
                    CoverageTileScene(visits: visits, candidates: candidates, heatmap: heatmap).frame(height: 210)
                        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 15))
                }
                HStack {
                    Label(heatmap ? "Darker = more saved visits" : "Recorded areas", systemImage: "square.fill").foregroundStyle(Theme.accent)
                    Spacer()
                    Label("Unvisited", systemImage: "square.dashed").foregroundStyle(.orange)
                }.font(.caption2)
                Toggle("Apple Maps imagery", isOn: $showMap).font(.subheadline)
                Text("Local grid works offline. Unvisited adjacent cells are not route directions and may be inaccessible.").font(.caption).foregroundStyle(.secondary)
            }.lifeCard()
        }
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Suggested walks", subtitle: "Repeat saved walks starting within 5 km of your last saved GPS fix.")
            if suggestions.isEmpty {
                Text("No nearby recorded walks yet. No routes have been invented.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(suggestions) { route in
                    Button {
                        selected = route.id
                        camera = .automatic
                    } label: {
                        HStack(spacing: 10) {
                            RouteThumbnail(segments: route.workout.segments).frame(width: 58, height: 49)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(route.workout.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.subheadline.bold())
                                Text("\(unit.distance(route.distanceFromLastFix, precision: 1)) \(unit.short) from last fix").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 1)
                            Text("\(unit.distance(route.workout.distanceMeters, precision: 1)) \(unit.short)").font(.caption.bold())
                        }.padding(9).background(chosen?.id == route.id ? Theme.soft : Theme.background, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityAddTraits(chosen?.id == route.id ? .isSelected : [])
                }
                if let chosen {
                    Button(life.state.savedRouteID == chosen.id ? "Remove saved route" : "Save repeat route") {
                        life.saveRoute(life.state.savedRouteID == chosen.id ? nil : chosen.id)
                    }.buttonStyle(PrimaryButtonStyle()).disabled(life.unavailable || !history.canSync)
                }
            }
            if let id = life.state.savedRouteID, let saved = workouts.first(where: { $0.id == id }) {
                NavigationLink { LifeMemoryDetail(id: saved.id) } label: { Label("Saved route · \(unit.distance(saved.distanceMeters)) \(unit.short)", systemImage: "bookmark.fill").font(.subheadline) }
            }
        }.lifeCard()
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Exploration challenge", subtitle: "Five new GPS cells in the past seven days.")
            ProgressView(value: Double(min(newAreas, 5)), total: 5).tint(Theme.accent)
            Text("\(min(newAreas, 5)) of 5 complete").font(.headline)
            Text("Explore only safe, accessible places. Recorded cells do not prove street coverage.").font(.caption).foregroundStyle(.secondary)
        }.lifeCard()
        NavigationLink { AdventuresView(initialSection: .territory) } label: { Label("Full territory history", systemImage: "map") }
    }
    private func cellColor(_ visit: ExploreVisit) -> Color {
        Color.green.opacity(heatmap ? min(0.85, 0.2 + Double(visit.sessions) * 0.12) : 0.45)
    }
}

private struct CoverageTileScene: View {
    let visits: [ExploreVisit]
    let candidates: [ExploreCell]
    let heatmap: Bool
    var body: some View {
        Canvas { context, size in
            guard let anchor = visits.first?.cell else { return }
            let tile = min(size.width, size.height) / 9
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func rect(_ row: Int, _ col: Int) -> CGRect {
                CGRect(x: center.x + CGFloat(col-anchor.column)*tile-tile/2, y: center.y - CGFloat(row-anchor.row)*tile-tile/2, width: tile-2, height: tile-2)
            }
            for row in -4...4 {
                for col in -4...4 {
                    let box = rect(anchor.row+row, anchor.column+col)
                    context.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(.secondary.opacity(0.18)), lineWidth: 0.8)
                }
            }
            for visit in visits where abs(visit.cell.row-anchor.row) <= 4 && abs(visit.cell.column-anchor.column) <= 4 {
                context.fill(Path(roundedRect: rect(visit.cell.row, visit.cell.column), cornerRadius: 3),
                    with: .color(Theme.accent.opacity(heatmap ? min(0.9, 0.2 + Double(visit.sessions)*0.13) : 0.55)))
            }
            for cell in candidates {
                context.stroke(Path(roundedRect: rect(cell.row, cell.column), cornerRadius: 3), with: .color(.orange),
                               style: StrokeStyle(lineWidth: 2, dash: [3,3]))
            }
            context.draw(Image(systemName: "location.circle.fill"), at: center)
        }.accessibilityLabel("Nine by nine local GPS cell grid centered on last saved area, \(candidates.count) adjacent unvisited cells")
    }
}

@MainActor
private struct LifePassportView: View {
    let summary: AdventureRules.Summary
    let now: Date
    @EnvironmentObject private var adventures: AdventureStore
    @AppStorage("distanceUnit") private var unit: DistanceUnit = .kilometers
    @State private var selected: LifeBadge?
    @State private var share: LifeSharePayload?
    var body: some View {
        let badges = LifeRules.badges(summary: summary, plots: adventures.state.filledPlots)
        let unlocked = badges.filter(\.earned).count
        let progress = adventures.state.progress(activities: summary.activities, now: now)
        SectionTitle(title: "Achievement passport", subtitle: "Little moments, lifetime milestones.")
        LifeHero {
            Text("Lifetime collection").font(.subheadline).foregroundStyle(Theme.heroText)
            HStack {
                Text("\(unlocked) / \(badges.count)").font(.system(size: 38, weight: .bold, design: .rounded))
                Spacer()
                Image(systemName: "medal.fill").font(.system(size: 45)).foregroundStyle(Theme.mint)
            }
            ProgressView(value: Double(unlocked), total: Double(badges.count)).tint(Theme.mint)
            Text("Unlock milestones with retained activity.").font(.caption).foregroundStyle(Theme.heroText)
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(badges) { badge in
                Button { selected = badge } label: {
                    VStack(spacing: 6) {
                        Image(systemName: badge.symbol).font(.title2.bold())
                            .foregroundStyle(badge.earned ? Color(red: 0.36, green: 0.22, blue: 0.06) : Color.secondary)
                            .frame(width: 51, height: 51)
                            .background(badge.earned ? Color(red: 0.91, green: 0.76, blue: 0.39) : Theme.soft, in: Circle())
                        Text(badge.title).font(.caption.bold()).lineLimit(2)
                        Text(badge.earned ? "Unlocked" : "Locked").font(.caption2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 110).padding(4)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
            }
        }
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "Journey stamps", subtitle: "Your actual virtual journey progress.")
            ForEach(VirtualJourney.allCases) { journey in
                let meters = progress[journey, default: 0]
                HStack(spacing: 10) {
                    Image(systemName: journey.symbol).font(.title2).foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44).background(Theme.soft, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(journey.title).font(.headline)
                        Text("\(unit.distance(meters, precision: 1)) / \(unit.distance(journey.targetMeters, precision: 1)) \(unit.short)").font(.caption)
                        ProgressView(value: meters, total: journey.targetMeters).tint(Theme.accent)
                    }
                    if meters >= journey.targetMeters { Image(systemName: "seal.checkmark.fill").foregroundStyle(Theme.accent).accessibilityLabel("Stamped") }
                }
            }
        }.lifeCard()
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "Seasonal trophy", subtitle: "Record 25 km during the current calendar quarter.")
            if let quarter = LifeRules.quarter(now: now) {
                let recap = LifeRules.recap(summary.activities, interval: quarter, now: now)
                Label(recap.distanceMeters >= 25_000 ? "Season trophy unlocked" : "\(unit.distance(recap.distanceMeters, precision: 1)) / \(unit.distance(25_000, precision: 1)) \(unit.short)", systemImage: "trophy.fill")
                    .foregroundStyle(Theme.accent)
                ProgressView(value: min(25_000, recap.distanceMeters), total: 25_000).tint(Theme.accent)
            }
        }.lifeCard()
        Button {
            share = LifeSharePayload.make(title: "Achievement passport", metric: "\(unlocked) milestones",
                detail: "\(unit.distance(summary.totalMeters, precision: 1)) \(unit.short) · \(summary.distinctCells) areas")
        } label: { Label("Share achievement showcase", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButtonStyle())
        NavigationLink { AdventuresView(initialSection: .records) } label: { Label("Personal records", systemImage: "trophy") }
        .sheet(item: $selected) { badge in
            VStack(spacing: 15) {
                Image(systemName: badge.symbol).font(.system(size: 55)).foregroundStyle(Theme.accent)
                Text(badge.title).font(.title.bold())
                Text(badge.requirement).multilineTextAlignment(.center)
                Text(badge.earned ? "Unlocked" : "Not unlocked yet").font(.headline).foregroundStyle(.secondary)
                Button("Done") { selected = nil }.buttonStyle(PrimaryButtonStyle())
            }.padding(25).presentationDetents([.medium])
        }
        .sheet(item: $share) { LifeShareSheet(payload: $0) }
    }
}
